from __future__ import annotations

import json
import logging
from typing import Protocol

import httpx

from .schemas import BackendJoke

logger = logging.getLogger(__name__)

_SYSTEM_PROMPT = (
    "You extract jokes from spoken video transcripts (stand-up clips, reels, shorts, or podcasts). "
    "Strip filler such as 'hey guys', 'welcome back', 'like and subscribe', and laughter cues while "
    "preserving comic timing. Respond with strict JSON matching:\n"
    '{"jokes": [{"title": "Short 2-5 word title", "fullText": "Complete joke text", '
    '"setup": "Optional setup line", "punchline": "Optional punchline", '
    '"themes": ["Observational"], "tags": ["standup", "clean"]}]}\n'
    "If no joke is present, return {\"jokes\": []}."
)


class JokeExtractor(Protocol):
    async def extract_jokes(self, transcript: str) -> list[BackendJoke] | None: ...


class OpenAIJokeExtractor:
    """Optional structured LLM joke extractor using an OpenAI-compatible Chat Completions API."""

    def __init__(
        self,
        *,
        api_key: str,
        base_url: str = "https://api.openai.com/v1",
        model: str = "gpt-4o-mini",
        timeout_seconds: float = 45.0,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.model = model
        self.timeout_seconds = timeout_seconds
        self._client = client

    async def extract_jokes(self, transcript: str) -> list[BackendJoke] | None:
        cleaned = transcript.strip()
        if not cleaned:
            return None

        endpoint = f"{self.base_url}/chat/completions"
        headers = {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json",
        }
        body = {
            "model": self.model,
            "temperature": 0.2,
            "response_format": {"type": "json_object"},
            "messages": [
                {"role": "system", "content": _SYSTEM_PROMPT},
                {
                    "role": "user",
                    "content": f"Extract the joke(s) from this transcript:\n\n{cleaned[:8000]}",
                },
            ],
        }

        owns_client = self._client is None
        client = self._client or httpx.AsyncClient(timeout=self.timeout_seconds)
        try:
            response = await client.post(endpoint, headers=headers, json=body)
            response.raise_for_status()
            payload = response.json()
            content = payload["choices"][0]["message"]["content"]
            parsed = json.loads(content)
            raw_jokes = parsed.get("jokes", [])
            if not isinstance(raw_jokes, list):
                return None

            jokes: list[BackendJoke] = []
            for item in raw_jokes:
                if not isinstance(item, dict):
                    continue
                full_text = str(item.get("fullText", "")).strip()
                if not full_text:
                    continue
                jokes.append(
                    BackendJoke(
                        title=(str(item["title"]).strip() if item.get("title") else None),
                        fullText=full_text,
                        setup=(str(item["setup"]).strip() if item.get("setup") else None),
                        punchline=(str(item["punchline"]).strip() if item.get("punchline") else None),
                        themes=[str(t).strip() for t in item.get("themes", []) if str(t).strip()] or None,
                        tags=[str(t).strip() for t in item.get("tags", []) if str(t).strip()] or None,
                    )
                )
            return jokes or None
        except Exception as exc:  # noqa: BLE001 — degrade gracefully to raw transcript
            logger.warning("LLM joke extraction failed; returning transcript only: %s", exc)
            return None
        finally:
            if owns_client:
                await client.aclose()
