from __future__ import annotations

import asyncio
import importlib.util
import mimetypes
from pathlib import Path
from typing import Protocol

import httpx

from .config import Settings


class TranscriptionError(RuntimeError):
    """Raised when audio transcription fails."""


class TranscriptionNotConfiguredError(TranscriptionError):
    """Raised when no transcription provider is configured or installed."""


class AudioTranscriber(Protocol):
    name: str

    async def transcribe(self, audio_path: Path) -> str: ...


class OpenAIWhisperTranscriber:
    """Transcribes audio files via any OpenAI-compatible `/audio/transcriptions` endpoint."""

    name = "openai-whisper"

    def __init__(
        self,
        *,
        api_key: str,
        base_url: str = "https://api.openai.com/v1",
        model: str = "whisper-1",
        timeout_seconds: float = 120.0,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.model = model
        self.timeout_seconds = timeout_seconds
        self._client = client

    async def transcribe(self, audio_path: Path) -> str:
        mime_type, _ = mimetypes.guess_type(audio_path.name)
        content_type = mime_type or "audio/mpeg"
        audio_bytes = audio_path.read_bytes()

        endpoint = f"{self.base_url}/audio/transcriptions"
        headers = {"Authorization": f"Bearer {self.api_key}"}
        files = {"file": (audio_path.name, audio_bytes, content_type)}
        data = {"model": self.model}

        owns_client = self._client is None
        client = self._client or httpx.AsyncClient(timeout=self.timeout_seconds)
        try:
            response = await client.post(endpoint, headers=headers, files=files, data=data)
        except httpx.HTTPError as exc:
            raise TranscriptionError(f"Whisper API request failed: {exc}") from exc
        finally:
            if owns_client:
                await client.aclose()

        if response.status_code >= 400:
            detail = response.text[:200]
            raise TranscriptionError(f"Whisper API returned HTTP {response.status_code}: {detail}")

        try:
            payload = response.json()
        except ValueError as exc:
            raise TranscriptionError("Whisper API returned non-JSON response.") from exc

        text = str(payload.get("text", "")).strip()
        if not text:
            raise TranscriptionError("Whisper API returned an empty transcript.")
        return text


class FasterWhisperTranscriber:
    """Self-hosted local transcription powered by `faster-whisper`."""

    name = "faster-whisper"

    def __init__(
        self,
        *,
        model_size: str = "small",
        device: str = "cpu",
        compute_type: str = "int8",
    ) -> None:
        self.model_size = model_size
        self.device = device
        self.compute_type = compute_type
        self._model = None

    def _load_model(self):
        if self._model is None:
            try:
                from faster_whisper import WhisperModel  # type: ignore[import-not-found]
            except ImportError as exc:
                raise TranscriptionNotConfiguredError(
                    "faster-whisper is not installed. Install with `pip install '.[local-whisper]'` "
                    "or configure OPENAI_API_KEY."
                ) from exc
            self._model = WhisperModel(
                self.model_size,
                device=self.device,
                compute_type=self.compute_type,
            )
        return self._model

    def _transcribe_sync(self, audio_path: Path) -> str:
        model = self._load_model()
        segments, _ = model.transcribe(str(audio_path), vad_filter=True)
        transcript = " ".join(seg.text.strip() for seg in segments if seg.text and seg.text.strip()).strip()
        if not transcript:
            raise TranscriptionError("Local Whisper returned an empty transcript.")
        return transcript

    async def transcribe(self, audio_path: Path) -> str:
        return await asyncio.to_thread(self._transcribe_sync, audio_path)


class UnconfiguredTranscriber:
    """Fallback placeholder when no Whisper backend is configured (subtitles still work)."""

    name = "none"

    async def transcribe(self, audio_path: Path) -> str:
        raise TranscriptionNotConfiguredError(
            "Audio transcription is not configured. Set OPENAI_API_KEY or install `faster-whisper`."
        )


def build_transcriber(settings: Settings) -> AudioTranscriber:
    backend = settings.transcriber_backend
    has_openai = bool(settings.openai_api_key.strip())
    has_faster_whisper = importlib.util.find_spec("faster_whisper") is not None

    if backend == "openai":
        if not has_openai:
            return UnconfiguredTranscriber()
        return OpenAIWhisperTranscriber(
            api_key=settings.openai_api_key.strip(),
            base_url=settings.openai_base_url,
            model=settings.whisper_model,
        )

    if backend == "faster-whisper":
        return FasterWhisperTranscriber(
            model_size=settings.faster_whisper_model,
            device=settings.faster_whisper_device,
            compute_type=settings.faster_whisper_compute_type,
        )

    # backend == "auto"
    if has_openai:
        return OpenAIWhisperTranscriber(
            api_key=settings.openai_api_key.strip(),
            base_url=settings.openai_base_url,
            model=settings.whisper_model,
        )
    if has_faster_whisper:
        return FasterWhisperTranscriber(
            model_size=settings.faster_whisper_model,
            device=settings.faster_whisper_device,
            compute_type=settings.faster_whisper_compute_type,
        )
    return UnconfiguredTranscriber()
