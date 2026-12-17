from __future__ import annotations

import socket

import pytest

from app.security import (
    SlidingWindowRateLimiter,
    URLValidationError,
    validate_video_url,
    verify_bearer_token,
)


def _public_resolver(hostname: str, port: int, type: int = 0):
    return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.216.34", port))]


def _private_resolver(hostname: str, port: int, type: int = 0):
    return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("10.0.0.15", port))]


def _metadata_resolver(hostname: str, port: int, type: int = 0):
    return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("169.254.169.254", port))]


@pytest.mark.parametrize(
    "url",
    [
        "https://www.tiktok.com/@comedian/video/7345678901234567890",
        "https://www.instagram.com/reel/C1234567890/",
        "https://x.com/comedian/status/1800000000000000000",
        "https://www.reddit.com/r/StandUpComedy/comments/abc123/great_bit/",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
    ],
)
def test_validate_video_url_accepts_public_social_urls(url: str) -> None:
    validated = validate_video_url(url, resolver=_public_resolver)
    assert validated == url


@pytest.mark.parametrize(
    "bad_url",
    [
        "",
        "   ",
        "ftp://example.com/video.mp4",
        "file:///etc/passwd",
        "javascript:alert(1)",
        "https://user:pass@example.com/video.mp4",
        "http://localhost:8080/secret",
        "http://127.0.0.1/admin",
        "http://[::1]/admin",
        "http://[::ffff:127.0.0.1]/admin",
        "http://169.254.169.254/latest/meta-data/",
        "http://10.0.0.1/internal",
        "http://192.168.1.10/stream",
        "http://service.internal/video",
        "http://printer.local/clip",
        "https://intranet/clip",
        "https://example.com/has space",
    ],
)
def test_validate_video_url_blocks_ssrf_and_invalid_inputs(bad_url: str) -> None:
    with pytest.raises(URLValidationError):
        validate_video_url(bad_url, resolver=_public_resolver)


def test_validate_video_url_blocks_dns_resolving_to_private_or_metadata_ip() -> None:
    with pytest.raises(URLValidationError, match="non-public"):
        validate_video_url("https://rebind.example.com/clip", resolver=_private_resolver)

    with pytest.raises(URLValidationError, match="non-public"):
        validate_video_url("https://meta.example.com/clip", resolver=_metadata_resolver)


def test_validate_video_url_enforces_domain_allowlist() -> None:
    allowlist = ["tiktok.com", "instagram.com", "youtube.com"]
    assert (
        validate_video_url(
            "https://www.tiktok.com/@comic/video/123",
            allowed_domains=allowlist,
            resolver=_public_resolver,
        )
        == "https://www.tiktok.com/@comic/video/123"
    )
    with pytest.raises(URLValidationError, match="allowlist"):
        validate_video_url(
            "https://evil.example.com/video",
            allowed_domains=allowlist,
            resolver=_public_resolver,
        )


def test_verify_bearer_token() -> None:
    # Auth disabled when token is empty
    assert verify_bearer_token(None, "") is True
    assert verify_bearer_token("Bearer anything", "") is True

    # Auth enabled
    assert verify_bearer_token(None, "secret-token") is False
    assert verify_bearer_token("Basic secret-token", "secret-token") is False
    assert verify_bearer_token("Bearer wrong-token", "secret-token") is False
    assert verify_bearer_token("Bearer secret-token", "secret-token") is True
    assert verify_bearer_token("bearer secret-token", "secret-token") is True


def test_sliding_window_rate_limiter() -> None:
    now = [100.0]
    limiter = SlidingWindowRateLimiter(max_requests=2, window_seconds=60, clock=lambda: now[0])

    assert limiter.check("1.2.3.4") == (True, 0)
    assert limiter.check("1.2.3.4") == (True, 0)
    allowed, retry_after = limiter.check("1.2.3.4")
    assert allowed is False
    assert retry_after == 60

    # Independent bucket for another IP
    assert limiter.check("5.6.7.8") == (True, 0)

    # After window passes, requests are allowed again
    now[0] = 161.0
    assert limiter.check("1.2.3.4") == (True, 0)
