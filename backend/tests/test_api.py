from __future__ import annotations

import socket
from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.extractor import MediaMetadata, VideoExtractionPipeline
from app.main import create_app
from app.schemas import BackendJoke
from app.security import SlidingWindowRateLimiter


def _public_resolver(hostname: str, port: int, type: int = 0):
    return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.216.34", port))]


class StubDownloader:
    def __init__(self, *, duration: float = 25.0, subtitle: str | None = None) -> None:
        self.duration = duration
        self.subtitle = subtitle

    async def probe(self, url: str) -> MediaMetadata:
        return MediaMetadata(title="Clip", duration_seconds=self.duration, has_subtitles=bool(self.subtitle))

    async def download_subtitles(self, url: str, target_dir: Path) -> Path | None:
        if not self.subtitle:
            return None
        path = target_dir / "clip.en.vtt"
        path.write_text(self.subtitle, encoding="utf-8")
        return path

    async def download_audio(self, url: str, target_dir: Path) -> Path:
        path = target_dir / "audio.mp3"
        path.write_bytes(b"fake-audio-bytes")
        return path


class StubTranscriber:
    name = "stub-whisper"

    async def transcribe(self, audio_path: Path) -> str:
        return "My boss told me to have a good day, so I went home."


class StubJokeExtractor:
    async def extract_jokes(self, transcript: str) -> list[BackendJoke]:
        return [
            BackendJoke(
                title="Good Day",
                fullText=transcript,
                setup="My boss told me to have a good day...",
                punchline="...so I went home.",
                themes=["Work & Office"],
                tags=["boss", "clean"],
            )
        ]


def _make_client(
    *,
    bearer_token: str = "top-secret-test-token",
    rate_limit: int = 20,
    duration: float = 25.0,
    with_jokes: bool = True,
) -> TestClient:
    settings = Settings(
        api_bearer_token=bearer_token,
        max_duration_seconds=300,
        max_filesize_mb=50,
        rate_limit_requests=rate_limit,
        rate_limit_window_seconds=60,
    )
    pipeline = VideoExtractionPipeline(
        settings=settings,
        downloader=StubDownloader(duration=duration),
        transcriber=StubTranscriber(),
        joke_extractor=StubJokeExtractor() if with_jokes else None,
    )
    app = create_app(
        settings,
        pipeline=pipeline,
        rate_limiter=SlidingWindowRateLimiter(max_requests=rate_limit, window_seconds=60),
        dns_resolver=_public_resolver,
    )
    return TestClient(app)


def test_health_endpoint() -> None:
    client = _make_client()
    response = client.get("/health")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert body["transcriber"] == "stub-whisper"
    assert body["auth_enabled"] is True
    assert body["llm_extraction"] is True


def test_extract_enforces_bearer_auth() -> None:
    client = _make_client(bearer_token="my-token")

    no_auth = client.post("/extract", json={"url": "https://www.tiktok.com/@comic/video/123"})
    assert no_auth.status_code == 401

    bad_auth = client.post(
        "/extract",
        json={"url": "https://www.tiktok.com/@comic/video/123"},
        headers={"Authorization": "Bearer wrong"},
    )
    assert bad_auth.status_code == 401

    ok = client.post(
        "/extract",
        json={"url": "https://www.tiktok.com/@comic/video/123"},
        headers={"Authorization": "Bearer my-token"},
    )
    assert ok.status_code == 200
    data = ok.json()
    assert "boss" in data["transcript"]
    assert len(data["jokes"]) == 1
    assert data["jokes"][0]["fullText"] == data["transcript"]
    assert data["jokes"][0]["themes"] == ["Work & Office"]


def test_extract_transcript_only_mode_matches_ios_contract() -> None:
    client = _make_client(bearer_token="", with_jokes=False)
    response = client.post("/extract", json={"url": "https://www.instagram.com/reel/C99999/"})
    assert response.status_code == 200
    data = response.json()
    assert data["transcript"] == "My boss told me to have a good day, so I went home."
    assert data["jokes"] is None


def test_extract_blocks_ssrf_urls() -> None:
    client = _make_client(bearer_token="")
    response = client.post("/extract", json={"url": "http://169.254.169.254/latest/meta-data/"})
    assert response.status_code == 400


def test_extract_rejects_oversized_duration_with_413() -> None:
    client = _make_client(bearer_token="", duration=600.0)
    response = client.post("/extract", json={"url": "https://x.com/comic/status/12345"})
    assert response.status_code == 413


def test_extract_enforces_rate_limit() -> None:
    client = _make_client(bearer_token="", rate_limit=2)
    url = "https://www.reddit.com/r/StandUpComedy/comments/abc/bit/"

    assert client.post("/extract", json={"url": url}).status_code == 200
    assert client.post("/extract", json={"url": url}).status_code == 200
    limited = client.post("/extract", json={"url": url})
    assert limited.status_code == 429
    assert int(limited.headers["Retry-After"]) >= 1
