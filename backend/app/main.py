from __future__ import annotations

import logging
import socket
from collections.abc import Callable
from typing import Any

from fastapi import FastAPI, Header, HTTPException, Request, status

from . import __version__
from .config import Settings
from .extractor import (
    ExtractionError,
    MediaDownloadError,
    MediaLimitExceededError,
    VideoExtractionPipeline,
    YtDlpDownloader,
)
from .joke_extractor import OpenAIJokeExtractor
from .schemas import ExtractRequest, ExtractResponse, HealthResponse
from .security import (
    SlidingWindowRateLimiter,
    URLValidationError,
    validate_video_url,
    verify_bearer_token,
)
from .transcriber import TranscriptionError, TranscriptionNotConfiguredError, build_transcriber

logger = logging.getLogger(__name__)


def _client_identifier(request: Request, trust_proxy_headers: bool) -> str:
    if trust_proxy_headers:
        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            first_ip = forwarded.split(",")[0].strip()
            if first_ip:
                return first_ip
    if request.client and request.client.host:
        return request.client.host
    return "unknown"


def create_app(
    settings: Settings | None = None,
    *,
    pipeline: VideoExtractionPipeline | None = None,
    rate_limiter: SlidingWindowRateLimiter | None = None,
    dns_resolver: Callable[..., list[Any]] = socket.getaddrinfo,
) -> FastAPI:
    cfg = settings or Settings()

    if pipeline is None:
        transcriber = build_transcriber(cfg)
        joke_extractor = (
            OpenAIJokeExtractor(
                api_key=cfg.openai_api_key.strip(),
                base_url=cfg.openai_base_url,
                model=cfg.llm_model,
            )
            if cfg.llm_extract_enabled and cfg.openai_api_key.strip()
            else None
        )
        downloader = YtDlpDownloader(cfg)
        active_pipeline = VideoExtractionPipeline(
            settings=cfg,
            downloader=downloader,
            transcriber=transcriber,
            joke_extractor=joke_extractor,
        )
    else:
        active_pipeline = pipeline

    limiter = rate_limiter or SlidingWindowRateLimiter(
        max_requests=cfg.rate_limit_requests,
        window_seconds=cfg.rate_limit_window_seconds,
    )

    app = FastAPI(
        title="Punchline Video Extractor",
        version=__version__,
        description="Companion yt-dlp + Whisper video-extractor backend for the Punchline iOS app.",
    )

    @app.get("/health", response_model=HealthResponse)
    async def health() -> HealthResponse:
        return HealthResponse(
            status="ok",
            version=__version__,
            transcriber=getattr(active_pipeline.transcriber, "name", "custom"),
            llm_extraction=active_pipeline.joke_extractor is not None,
            auth_enabled=bool(cfg.api_bearer_token.strip()),
        )

    @app.post("/extract", response_model=ExtractResponse)
    async def extract_video(
        payload: ExtractRequest,
        request: Request,
        authorization: str | None = Header(default=None),
    ) -> ExtractResponse:
        # 1. Bearer authentication
        if not verify_bearer_token(authorization, cfg.api_bearer_token):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid or missing Bearer token.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        # 2. Per-client sliding-window rate limiting
        client_id = _client_identifier(request, cfg.trust_proxy_headers)
        allowed, retry_after = limiter.check(client_id)
        if not allowed:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Rate limit exceeded. Please try again later.",
                headers={"Retry-After": str(retry_after)},
            )

        # 3. URL + SSRF validation
        try:
            validated_url = validate_video_url(
                payload.url,
                allowed_domains=cfg.allowed_domain_list or None,
                resolver=dns_resolver,
            )
        except URLValidationError as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(exc),
            ) from exc

        # 4. Subtitle / audio extraction + transcription + optional LLM joke extraction
        try:
            return await active_pipeline.extract(validated_url)
        except MediaLimitExceededError as exc:
            raise HTTPException(
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                detail=str(exc),
            ) from exc
        except TranscriptionNotConfiguredError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail=str(exc),
            ) from exc
        except (MediaDownloadError, TranscriptionError, ExtractionError) as exc:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=str(exc),
            ) from exc
        except TimeoutError as exc:
            raise HTTPException(
                status_code=status.HTTP_504_GATEWAY_TIMEOUT,
                detail="Timed out while extracting media.",
            ) from exc

    return app


app = create_app()
