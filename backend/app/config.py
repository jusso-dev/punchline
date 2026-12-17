from __future__ import annotations

from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Runtime configuration loaded from environment variables or `.env`."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # Authentication
    api_bearer_token: str = Field(
        default="",
        description="Optional Bearer token required on POST /extract when set.",
    )

    # Guardrails
    max_duration_seconds: int = Field(default=300, ge=1, le=3600)
    max_filesize_mb: int = Field(default=50, ge=1, le=500)
    ytdlp_timeout_seconds: int = Field(default=90, ge=5, le=600)
    ytdlp_cookies_file: str = Field(default="")
    subtitle_languages: str = Field(default="en,en-US,en-GB")
    allowed_domains: str = Field(
        default="",
        description="Optional comma-separated domain allowlist; empty allows any public non-SSRF host.",
    )

    # Rate limiting (per client IP)
    rate_limit_requests: int = Field(default=20, ge=1)
    rate_limit_window_seconds: int = Field(default=60, ge=1)
    trust_proxy_headers: bool = Field(default=False)

    # Transcription
    transcriber_backend: Literal["auto", "openai", "faster-whisper"] = Field(default="auto")
    openai_api_key: str = Field(default="")
    openai_base_url: str = Field(default="https://api.openai.com/v1")
    whisper_model: str = Field(default="whisper-1")
    faster_whisper_model: str = Field(default="small")
    faster_whisper_device: str = Field(default="cpu")
    faster_whisper_compute_type: str = Field(default="int8")

    # Optional structured LLM joke extraction
    llm_extract_enabled: bool = Field(default=False)
    llm_model: str = Field(default="gpt-4o-mini")

    @property
    def max_filesize_bytes(self) -> int:
        return self.max_filesize_mb * 1024 * 1024

    @property
    def subtitle_language_list(self) -> list[str]:
        return [lang.strip() for lang in self.subtitle_languages.split(",") if lang.strip()]

    @property
    def allowed_domain_list(self) -> list[str]:
        return [d.strip().lower().lstrip(".") for d in self.allowed_domains.split(",") if d.strip()]
