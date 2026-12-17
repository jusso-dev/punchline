from __future__ import annotations

import html
import json
import re
from pathlib import Path
from xml.etree import ElementTree

_TIMESTAMP_LINE_RE = re.compile(
    r"^\s*\d{1,2}:\d{2}(?::\d{2})?[.,]\d{3}\s*-->\s*\d{1,2}:\d{2}(?::\d{2})?[.,]\d{3}.*$"
)
_SEQUENCE_NUM_RE = re.compile(r"^\s*\d+\s*$")
_TAG_RE = re.compile(r"<[^>]+>")
_MULTI_SPACE_RE = re.compile(r"\s+")


def _clean_line(line: str) -> str:
    text = _TAG_RE.sub("", line)
    text = html.unescape(text)
    text = _MULTI_SPACE_RE.sub(" ", text).strip()
    return text


def _merge_rolling_lines(lines: list[str]) -> str:
    """Collapse rolling/overlapping auto-caption lines without losing sentences."""
    merged: list[str] = []
    for raw in lines:
        cleaned = _clean_line(raw)
        if not cleaned:
            continue
        if merged:
            prev = merged[-1]
            if cleaned == prev:
                continue
            # Rolling captions often repeat the previous line with more words appended
            if cleaned.startswith(prev):
                merged[-1] = cleaned
                continue
            if prev.endswith(cleaned):
                continue
        merged.append(cleaned)
    return _MULTI_SPACE_RE.sub(" ", " ".join(merged)).strip()


def parse_vtt_or_srt(content: str) -> str:
    """Parse WebVTT or SubRip (.srt) subtitle text into a clean plain-text transcript."""
    lines: list[str] = []
    skip_block = False

    for raw_line in content.splitlines():
        stripped = raw_line.strip()
        if not stripped:
            skip_block = False
            continue

        upper = stripped.upper()
        if upper.startswith("WEBVTT") or upper.startswith("KIND:") or upper.startswith("LANGUAGE:"):
            continue
        if upper.startswith("NOTE") or upper.startswith("STYLE") or upper.startswith("REGION"):
            skip_block = True
            continue
        if skip_block:
            continue
        if _SEQUENCE_NUM_RE.match(stripped) or _TIMESTAMP_LINE_RE.match(stripped):
            continue

        lines.append(stripped)

    return _merge_rolling_lines(lines)


def parse_json3(content: str) -> str:
    """Parse YouTube JSON3 caption payload into plain text."""
    try:
        payload = json.loads(content)
    except json.JSONDecodeError:
        return ""

    events = payload.get("events")
    if not isinstance(events, list):
        return ""

    chunks: list[str] = []
    for event in events:
        if not isinstance(event, dict):
            continue
        segs = event.get("segs")
        if not isinstance(segs, list):
            continue
        line = "".join(seg.get("utf8", "") for seg in segs if isinstance(seg, dict))
        cleaned = _clean_line(line)
        if cleaned:
            chunks.append(cleaned)

    return _merge_rolling_lines(chunks)


def parse_xml_captions(content: str) -> str:
    """Parse YouTube XML timedtext / srv3 / TTML captions into plain text."""
    try:
        root = ElementTree.fromstring(content)
    except ElementTree.ParseError:
        return ""

    chunks: list[str] = []
    for elem in root.iter():
        tag = elem.tag.split("}")[-1].lower()
        if tag in {"text", "p"}:
            text = "".join(elem.itertext())
            cleaned = _clean_line(text)
            if cleaned:
                chunks.append(cleaned)

    return _merge_rolling_lines(chunks)


def parse_subtitle_file(path: Path) -> str:
    """Read and parse a downloaded subtitle file according to its format."""
    content = path.read_text(encoding="utf-8", errors="replace").strip()
    if not content:
        return ""

    suffix = path.suffix.lower()
    if suffix == ".json3" or content.startswith("{"):
        parsed = parse_json3(content)
        if parsed:
            return parsed

    if suffix in {".xml", ".ttml", ".srv3", ".srv2", ".srv1"} or content.startswith("<"):
        parsed = parse_xml_captions(content)
        if parsed:
            return parsed

    return parse_vtt_or_srt(content)
