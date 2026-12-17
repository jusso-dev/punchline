from __future__ import annotations

import asyncio
import logging
import shutil
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Protocol

from .config import Settings
from .joke_extractor import JokeExtractor
from .schemas import ExtractResponse
from .subtitles import parse_subtitle_file
from .transcriber import AudioTranscriber

logger = logging.getLogger(__name__)


class ExtractionError(RuntimeError):
    """Base error raised during media probing or downloading."""


class MediaLimitExceededError(ExtractionError):
    """Raised when media exceeds configured duration or file-size guardrails."""


class MediaDownloadError(ExtractionError):
    """Raised when yt-dlp cannot fetch metadata, subtitles, or audio."""


@dataclass(slots=True)
class MediaMetadata:
    title: str | None = None
    duration_seconds: float | None = None
    filesize_bytes: int | None = None
    has_subtitles: bool = False


class MediaDownloader(Protocol):
    """Protocol abstracting yt-dlp calls so the pipeline can be unit-tested cleanly."""

    async def probe(self, url: str) -> MediaMetadata: ...

    async def download_subtitles(self, url: str, target_dir: Path) -> Path | None: ...

    async def download_audio(self, url: str, target_dir: Path) -> Path: ...


class YtDlpDownloader:
    """Concrete yt-dlp implementation with duration/filesize guardrails."""

    _SUBTITLE_EXTS = {".vtt", ".srt", ".json3", ".srv3", ".ttml", ".xml"}
    _AUDIO_EXTS = {".mp3", ".m4a", ".opus", ".webm", ".ogg", ".wav", ".aac", ".mp4"}

    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def _base_options(self) -> dict[str, Any]:
        opts: dict[str, Any] = {
            "quiet": True,
            "no_warnings": True,
            "noplaylist": True,
            "socket_timeout": min(30, self.settings.ytdlp_timeout_seconds),
            "retries": 2,
            "restrictfilenames": True,
        }
        cookies = self.settings.ytdlp_cookies_file.strip()
        if cookies:
            opts["cookiefile"] = cookies
        return opts

    def _probe_sync(self, url: str) -> MediaMetadata:
        import yt_dlp

        opts = self._base_options()
        opts["skip_download"] = True

        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                info = ydl.extract_info(url, download=False)
        except Exception as exc:  # noqa: BLE001
            raise MediaDownloadError(f"yt-dlp failed to inspect URL: {exc}") from exc

        if not isinstance(info, dict):
            raise MediaDownloadError("yt-dlp did not return valid media metadata.")

        duration = info.get("duration")
        filesize = info.get("filesize") or info.get("filesize_approx")
        subs = info.get("subtitles") or {}
        auto_subs = info.get("automatic_captions") or {}
        has_subs = bool(subs or auto_subs)

        return MediaMetadata(
            title=info.get("title"),
            duration_seconds=float(duration) if duration is not None else None,
            filesize_bytes=int(filesize) if filesize is not None else None,
            has_subtitles=has_subs,
        )

    def _download_subtitles_sync(self, url: str, target_dir: Path) -> Path | None:
        import yt_dlp

        opts = self._base_options()
        opts.update(
            {
                "skip_download": True,
                "writesubtitles": True,
                "writeautomaticsub": True,
                "subtitleslangs": self.settings.subtitle_language_list or ["en"],
                "subtitlesformat": "vtt/srt/json3/best",
                "outtmpl": str(target_dir / "clip.%(ext)s"),
            }
        )

        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                ydl.download([url])
        except Exception as exc:  # noqa: BLE001
            logger.info("Subtitle download skipped/failed for %s: %s", url, exc)
            return None

        candidates = [
            p
            for p in sorted(target_dir.iterdir())
            if p.is_file() and p.suffix.lower() in self._SUBTITLE_EXTS and p.stat().st_size > 0
        ]
        return candidates[0] if candidates else None

    def _download_audio_sync(self, url: str, target_dir: Path) -> Path:
        import yt_dlp

        max_bytes = self.settings.max_filesize_bytes
        opts = self._base_options()
        opts.update(
            {
                "format": f"bestaudio[filesize<={max_bytes}]/bestaudio[filesize_approx<={max_bytes}]/bestaudio/best",
                "max_filesize": max_bytes,
                "outtmpl": str(target_dir / "audio.%(ext)s"),
            }
        )

        if shutil.which("ffmpeg"):
            opts["postprocessors"] = [
                {
                    "key": "FFmpegExtractAudio",
                    "preferredcodec": "mp3",
                    "preferredquality": "64",
                }
            ]

        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                ydl.download([url])
        except Exception as exc:  # noqa: BLE001
            raise MediaDownloadError(f"yt-dlp failed to download audio: {exc}") from exc

        candidates = [
            p
            for p in sorted(target_dir.iterdir())
            if p.is_file()
            and p.suffix.lower() in self._AUDIO_EXTS
            and not p.name.endswith(".part")
            and p.stat().st_size > 0
        ]
        if not candidates:
            raise MediaDownloadError("yt-dlp did not produce an audio file.")
        return candidates[0]

    async def probe(self, url: str) -> MediaMetadata:
        return await asyncio.wait_for(
            asyncio.to_thread(self._probe_sync, url),
            timeout=self.settings.ytdlp_timeout_seconds,
        )

    async def download_subtitles(self, url: str, target_dir: Path) -> Path | None:
        return await asyncio.wait_for(
            asyncio.to_thread(self._download_subtitles_sync, url, target_dir),
            timeout=self.settings.ytdlp_timeout_seconds,
        )

    async def download_audio(self, url: str, target_dir: Path) -> Path:
        return await asyncio.wait_for(
            asyncio.to_thread(self._download_audio_sync, url, target_dir),
            timeout=self.settings.ytdlp_timeout_seconds,
        )


class VideoExtractionPipeline:
    """Orchestrates guardrail checks, subtitle extraction, Whisper fallback, and optional LLM extraction."""

    def __init__(
        self,
        *,
        settings: Settings,
        downloader: MediaDownloader,
        transcriber: AudioTranscriber,
        joke_extractor: JokeExtractor | None = None,
    ) -> None:
        self.settings = settings
        self.downloader = downloader
        self.transcriber = transcriber
        self.joke_extractor = joke_extractor

    async def extract(self, url: str) -> ExtractResponse:
        metadata = await self.downloader.probe(url)

        if (
            metadata.duration_seconds is not None
            and metadata.duration_seconds > self.settings.max_duration_seconds
        ):
            raise MediaLimitExceededError(
                f"Video duration ({int(metadata.duration_seconds)}s) exceeds the "
                f"{self.settings.max_duration_seconds}s limit."
            )

        if (
            metadata.filesize_bytes is not None
            and metadata.filesize_bytes > self.settings.max_filesize_bytes
        ):
            raise MediaLimitExceededError(
                f"Media size exceeds the {self.settings.max_filesize_mb} MB limit."
            )

        transcript = ""
        with tempfile.TemporaryDirectory(prefix="punchline-extract-") as tmp:
            tmp_dir = Path(tmp)

            # 1. Try fast subtitle extraction first (works for YouTube & captioned clips)
            sub_path = await self.downloader.download_subtitles(url, tmp_dir)
            if sub_path is not None and sub_path.exists():
                transcript = parse_subtitle_file(sub_path)

            # 2. Fallback to audio download + Whisper transcription (TikTok, Reels, X, Reddit,
            #    caption-less or PO-token-gated YouTube videos)
            if not transcript:
                audio_path = await self.downloader.download_audio(url, tmp_dir)
                size_bytes = audio_path.stat().st_size
                if size_bytes > self.settings.max_filesize_bytes:
                    raise MediaLimitExceededError(
                        f"Downloaded audio ({size_bytes // (1024 * 1024)} MB) exceeds the "
                        f"{self.settings.max_filesize_mb} MB limit."
                    )
                transcript = (await self.transcriber.transcribe(audio_path)).strip()

        if not transcript:
            raise ExtractionError("Could not obtain a transcript from subtitles or audio.")

        jokes = None
        if self.joke_extractor is not None:
            jokes = await self.joke_extractor.extract_jokes(transcript)

        return ExtractResponse(transcript=transcript, jokes=jokes)
