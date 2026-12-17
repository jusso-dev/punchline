# Punchline Companion Video-Extractor Backend

A lightweight FastAPI service powered by `yt-dlp` and Whisper (`OpenAI Whisper API` or self-hosted `faster-whisper`) that extracts transcripts—and optionally structured jokes—from TikTok, Instagram Reels, X/Twitter, Reddit, Facebook, Vimeo, and PO-token-gated or caption-less YouTube links.

## Endpoints

### `GET /health`
Returns service health, active transcription backend, and auth/LLM status.

### `POST /extract`
Matches the `BackendVideoExtractor.swift` contract in the Punchline iOS app:

```http
POST /extract
Content-Type: application/json
Authorization: Bearer <API_BEARER_TOKEN>

{
  "url": "https://www.tiktok.com/@comedian/video/123456"
}
```

Response (`200 OK`):

```json
{
  "transcript": "Why do programmers prefer dark mode? Because light attracts bugs.",
  "jokes": null
}
```

When `LLM_EXTRACT_ENABLED=false` (the default), the service returns the clean `transcript` and Punchline's on-device Apple Intelligence (`FoundationModels`) extracts structured setup/punchline/themes/tags on the iPhone. Set `LLM_EXTRACT_ENABLED=true` with `OPENAI_API_KEY` to return structured `jokes` directly from the backend.

## Pipeline & Guardrails

1. **Bearer Token Auth**: Constant-time token verification when `API_BEARER_TOKEN` is set.
2. **Rate Limiting**: Per-IP sliding-window limiter (`RATE_LIMIT_REQUESTS` per `RATE_LIMIT_WINDOW_SECONDS`) returning `429 Too Many Requests` + `Retry-After`.
3. **SSRF Protection**: Rejects non-HTTP(S) schemes, embedded credentials, local/internal hostnames, and private/loopback/link-local/metadata IP addresses (including DNS-resolved IPs). Supports an optional `ALLOWED_DOMAINS` allowlist.
4. **Duration & Size Limits**: Probes media metadata first and enforces `MAX_DURATION_SECONDS` (default `300s`) and `MAX_FILESIZE_MB` (default `50 MB`).
5. **Subtitle-First with Whisper Fallback**: Attempts fast subtitle download (`vtt`/`srt`/`json3`/`xml`) via `yt-dlp` first; if captions are missing, empty, or PO-token-gated, downloads the audio stream and transcribes it with Whisper.

## Quick Start

### Local (with `uv`)

```bash
cd backend
cp .env.example .env
# Edit .env and set API_BEARER_TOKEN + OPENAI_API_KEY (or install local-whisper)
uv run --extra dev pytest
uv run uvicorn app.main:app --host 0.0.0.0 --port 8080
```

### Docker Compose

```bash
cd backend
cp .env.example .env
docker compose up --build -d
```

Then in the Punchline iOS app, open **Settings -> Optional Video Extractor Backend** and enter:
- **Endpoint URL**: `https://<your-host>/extract`
- **Bearer Token**: matching `API_BEARER_TOKEN`
