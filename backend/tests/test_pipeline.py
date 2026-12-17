from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest

from app.config import Settings
from app.extractor import MediaLimitExceededError, MediaMetadata, VideoExtractionPipeline
from app.joke_extractor import OpenAIJokeExtractor
from app.schemas import BackendJoke
from app.transcriber import OpenAIWhisperTranscriber


class FakeDownloader:
    def __init__(
        self,
        *,
        metadata: MediaMetadata,
        subtitle_content: str | None = None,
        audio_bytes: bytes = b"fake-mp3-data",
    ) -> None:
        self.metadata = metadata
        self.subtitle_content = subtitle_content
        self.audio_bytes = audio_bytes
        self.audio_downloaded = False

    async def probe(self, url: str) -> MediaMetadata:
        return self.metadata

    async def download_subtitles(self, url: str, target_dir: Path) -> Path | None:
        if self.subtitle_content is None:
            return None
        path = target_dir / "clip.en.vtt"
        path.write_text(self.subtitle_content, encoding="utf-8")
        return path

    async def download_audio(self, url: str, target_dir: Path) -> Path:
        self.audio_downloaded = True
        path = target_dir / "audio.mp3"
        path.write_bytes(self.audio_bytes)
        return path


class FakeTranscriber:
    name = "fake-whisper"

    def __init__(self, transcript: str) -> None:
        self.transcript = transcript
        self.called = False

    async def transcribe(self, audio_path: Path) -> str:
        self.called = True
        return self.transcript


class FakeJokeExtractor:
    def __init__(self, jokes: list[BackendJoke] | None) -> None:
        self.jokes = jokes

    async def extract_jokes(self, transcript: str) -> list[BackendJoke] | None:
        return self.jokes


async def test_pipeline_prefers_subtitles_and_skips_whisper() -> None:
    downloader = FakeDownloader(
        metadata=MediaMetadata(title="Standup Clip", duration_seconds=45, has_subtitles=True),
        subtitle_content="WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nWhy do devs love dark mode? Light attracts bugs.\n",
    )
    transcriber = FakeTranscriber("should not be called")
    pipeline = VideoExtractionPipeline(
        settings=Settings(max_duration_seconds=300, max_filesize_mb=50),
        downloader=downloader,
        transcriber=transcriber,
    )

    result = await pipeline.extract("https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    assert result.transcript == "Why do devs love dark mode? Light attracts bugs."
    assert result.jokes is None
    assert downloader.audio_downloaded is False
    assert transcriber.called is False


async def test_pipeline_falls_back_to_audio_and_whisper_when_subtitles_missing_or_empty() -> None:
    downloader = FakeDownloader(
        metadata=MediaMetadata(title="TikTok Reel", duration_seconds=32, has_subtitles=False),
        subtitle_content="WEBVTT\n\n",  # empty subtitle track (e.g. PO-token or blank)
    )
    transcriber = FakeTranscriber("I told my suitcase no vacation this year. Now I have emotional baggage.")
    pipeline = VideoExtractionPipeline(
        settings=Settings(max_duration_seconds=300, max_filesize_mb=50),
        downloader=downloader,
        transcriber=transcriber,
    )

    result = await pipeline.extract("https://www.tiktok.com/@comedian/video/123456")
    assert downloader.audio_downloaded is True
    assert transcriber.called is True
    assert "emotional baggage" in (result.transcript or "")


async def test_pipeline_youtube_captionless_falls_back_to_audio_and_whisper() -> None:
    downloader = FakeDownloader(
        metadata=MediaMetadata(title="Caption-less YouTube Short", duration_seconds=28, has_subtitles=False),
        subtitle_content=None,
    )
    transcriber = FakeTranscriber("Why did the scarecrow win an award? Because he was outstanding in his field.")
    pipeline = VideoExtractionPipeline(
        settings=Settings(max_duration_seconds=300, max_filesize_mb=50),
        downloader=downloader,
        transcriber=transcriber,
    )

    result = await pipeline.extract("https://youtube.com/shorts/xyz98765432")
    assert downloader.audio_downloaded is True
    assert transcriber.called is True
    assert "scarecrow" in (result.transcript or "")


async def test_pipeline_enforces_duration_and_filesize_guardrails() -> None:
    long_downloader = FakeDownloader(
        metadata=MediaMetadata(title="Full Special", duration_seconds=900),
    )
    pipeline = VideoExtractionPipeline(
        settings=Settings(max_duration_seconds=180, max_filesize_mb=20),
        downloader=long_downloader,
        transcriber=FakeTranscriber("unused"),
    )
    with pytest.raises(MediaLimitExceededError, match="duration"):
        await pipeline.extract("https://www.youtube.com/watch?v=dQw4w9WgXcQ")

    huge_downloader = FakeDownloader(
        metadata=MediaMetadata(title="Huge File", duration_seconds=20),
        subtitle_content=None,
        audio_bytes=b"x" * (2 * 1024 * 1024),
    )
    small_limit_pipeline = VideoExtractionPipeline(
        settings=Settings(max_duration_seconds=180, max_filesize_mb=1),
        downloader=huge_downloader,
        transcriber=FakeTranscriber("unused"),
    )
    with pytest.raises(MediaLimitExceededError, match="MB limit"):
        await small_limit_pipeline.extract("https://www.instagram.com/reel/C12345/")


async def test_openai_whisper_transcriber_with_mock_transport(tmp_path: Path) -> None:
    audio_file = tmp_path / "sample.mp3"
    audio_file.write_bytes(b"ID3-fake-audio")

    def handler(request: httpx.Request) -> httpx.Response:
        assert request.url == httpx.URL("https://api.openai.com/v1/audio/transcriptions")
        assert request.headers["Authorization"] == "Bearer test-key"
        return httpx.Response(200, json={"text": "Why did the scarecrow win an award? He was outstanding."})

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as client:
        transcriber = OpenAIWhisperTranscriber(api_key="test-key", client=client)
        text = await transcriber.transcribe(audio_file)

    assert "scarecrow" in text


async def test_openai_joke_extractor_parses_structured_jokes_and_degrades_on_error() -> None:
    jokes_payload = {
        "jokes": [
            {
                "title": "Dark Mode",
                "fullText": "Why do programmers prefer dark mode? Because light attracts bugs.",
                "setup": "Why do programmers prefer dark mode?",
                "punchline": "Because light attracts bugs.",
                "themes": ["Tech & Coding"],
                "tags": ["coding", "clean"],
            }
        ]
    }

    def ok_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={"choices": [{"message": {"content": json.dumps(jokes_payload)}}]},
        )

    async with httpx.AsyncClient(transport=httpx.MockTransport(ok_handler)) as client:
        extractor = OpenAIJokeExtractor(api_key="test-key", client=client)
        jokes = await extractor.extract_jokes("Why do programmers prefer dark mode? Because light attracts bugs.")

    assert jokes is not None
    assert len(jokes) == 1
    assert jokes[0].title == "Dark Mode"
    assert jokes[0].punchline == "Because light attracts bugs."

    def error_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(500, text="upstream failure")

    async with httpx.AsyncClient(transport=httpx.MockTransport(error_handler)) as client:
        extractor = OpenAIJokeExtractor(api_key="test-key", client=client)
        degraded = await extractor.extract_jokes("Some transcript")

    assert degraded is None
