from __future__ import annotations

from pydantic import BaseModel, Field


class ExtractRequest(BaseModel):
    """Request payload sent by Punchline iOS `BackendVideoExtractor`."""

    url: str = Field(..., min_length=1, max_length=2048)


class BackendJoke(BaseModel):
    """Matches `BackendExtractResponse.BackendJoke` in `BackendVideoExtractor.swift`."""

    title: str | None = None
    fullText: str = Field(..., min_length=1)
    setup: str | None = None
    punchline: str | None = None
    themes: list[str] | None = None
    tags: list[str] | None = None


class ExtractResponse(BaseModel):
    """Matches `BackendExtractResponse` in `BackendVideoExtractor.swift`."""

    transcript: str | None = None
    jokes: list[BackendJoke] | None = None


class HealthResponse(BaseModel):
    status: str
    version: str
    transcriber: str
    llm_extraction: bool
    auth_enabled: bool
