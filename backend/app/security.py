from __future__ import annotations

import hmac
import ipaddress
import math
import socket
import threading
import time
from collections import defaultdict, deque
from collections.abc import Callable
from typing import Any
from urllib.parse import urlparse


class URLValidationError(ValueError):
    """Raised when a submitted video URL fails scheme, allowlist, or SSRF validation."""


_BLOCKED_HOSTNAMES = {
    "localhost",
    "localhost.localdomain",
    "ip6-localhost",
    "ip6-loopback",
    "metadata.google.internal",
    "metadata",
}

_BLOCKED_SUFFIXES = (
    ".local",
    ".localhost",
    ".internal",
    ".localdomain",
    ".home.arpa",
)


def _is_disallowed_ip(ip_str: str) -> bool:
    try:
        ip = ipaddress.ip_address(ip_str)
    except ValueError:
        return True

    # Unwrap IPv4-mapped IPv6 addresses (e.g. ::ffff:127.0.0.1)
    if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped is not None:
        ip = ip.ipv4_mapped

    return (
        ip.is_private
        or ip.is_loopback
        or ip.is_link_local
        or ip.is_multicast
        or ip.is_reserved
        or ip.is_unspecified
        or not ip.is_global
    )


def _host_matches_allowlist(hostname: str, allowed_domains: list[str]) -> bool:
    host = hostname.lower().rstrip(".")
    for domain in allowed_domains:
        normalized = domain.lower().strip().lstrip(".").rstrip(".")
        if not normalized:
            continue
        if host == normalized or host.endswith(f".{normalized}"):
            return True
    return False


def validate_video_url(
    raw_url: str,
    *,
    allowed_domains: list[str] | None = None,
    resolver: Callable[..., list[Any]] = socket.getaddrinfo,
) -> str:
    """Validate URL format, optional domain allowlist, and block SSRF targets."""
    cleaned = raw_url.strip()
    if not cleaned:
        raise URLValidationError("URL must not be empty.")
    if len(cleaned) > 2048:
        raise URLValidationError("URL exceeds maximum allowed length.")
    if any(ch.isspace() for ch in cleaned):
        raise URLValidationError("URL must not contain whitespace.")

    parsed = urlparse(cleaned)
    scheme = (parsed.scheme or "").lower()
    if scheme not in {"http", "https"}:
        raise URLValidationError("Only http and https URLs are supported.")

    if parsed.username or parsed.password:
        raise URLValidationError("URLs with embedded credentials are not allowed.")

    hostname = (parsed.hostname or "").strip().lower().rstrip(".")
    if not hostname:
        raise URLValidationError("URL must include a valid hostname.")

    if hostname in _BLOCKED_HOSTNAMES or any(hostname.endswith(sfx) for sfx in _BLOCKED_SUFFIXES):
        raise URLValidationError("Requests to local or internal hosts are not allowed.")

    # Check if hostname is a literal IP address
    try:
        ipaddress.ip_address(hostname)
        is_literal_ip = True
    except ValueError:
        is_literal_ip = False

    if is_literal_ip:
        if _is_disallowed_ip(hostname):
            raise URLValidationError("Requests to private or non-public IP addresses are not allowed.")
        if allowed_domains:
            raise URLValidationError("IP-literal URLs are not permitted when a domain allowlist is configured.")
    else:
        if "." not in hostname:
            raise URLValidationError("Hostname must be a fully qualified domain name.")

        if allowed_domains and not _host_matches_allowlist(hostname, allowed_domains):
            raise URLValidationError(f"Domain '{hostname}' is not in the configured allowlist.")

        port = parsed.port or (443 if scheme == "https" else 80)
        try:
            addr_infos = resolver(hostname, port, type=socket.SOCK_STREAM)
        except socket.gaierror as exc:
            raise URLValidationError(f"Could not resolve hostname '{hostname}'.") from exc

        if not addr_infos:
            raise URLValidationError(f"Hostname '{hostname}' did not resolve to any address.")

        for info in addr_infos:
            sockaddr = info[4]
            resolved_ip = sockaddr[0]
            if _is_disallowed_ip(resolved_ip):
                raise URLValidationError(
                    f"Hostname '{hostname}' resolved to a non-public address and was blocked."
                )

    return cleaned


def verify_bearer_token(authorization_header: str | None, expected_token: str) -> bool:
    """Constant-time Bearer token verification. Returns True if auth is disabled or token matches."""
    configured = expected_token.strip()
    if not configured:
        return True
    if not authorization_header:
        return False

    parts = authorization_header.strip().split(" ", 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return False

    provided = parts[1].strip()
    return hmac.compare_digest(provided.encode("utf-8"), configured.encode("utf-8"))


class SlidingWindowRateLimiter:
    """Thread-safe in-memory sliding-window rate limiter keyed by client identifier."""

    def __init__(
        self,
        max_requests: int,
        window_seconds: int,
        *,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.max_requests = max(1, max_requests)
        self.window_seconds = max(1, window_seconds)
        self._clock = clock
        self._buckets: dict[str, deque[float]] = defaultdict(deque)
        self._lock = threading.Lock()

    def check(self, key: str) -> tuple[bool, int]:
        """Record a request if under limit. Returns `(allowed, retry_after_seconds)`."""
        now = self._clock()
        cutoff = now - self.window_seconds

        with self._lock:
            bucket = self._buckets[key]
            while bucket and bucket[0] <= cutoff:
                bucket.popleft()

            if len(bucket) >= self.max_requests:
                retry_after = max(1, math.ceil(bucket[0] + self.window_seconds - now))
                return False, retry_after

            bucket.append(now)
            return True, 0
