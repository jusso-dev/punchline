from __future__ import annotations

from pathlib import Path

from app.subtitles import parse_json3, parse_subtitle_file, parse_vtt_or_srt, parse_xml_captions


def test_parse_vtt_strips_headers_tags_and_rolling_duplicates() -> None:
    vtt = """WEBVTT
Kind: captions
Language: en

NOTE auto-generated captions

00:00:00.000 --> 00:00:02.000 align:start position:0%
Why did the <c>coffee</c>

00:00:02.000 --> 00:00:04.000
Why did the coffee file a police report?

00:00:04.000 --> 00:00:06.000
It got mugged &amp; robbed!
"""
    assert parse_vtt_or_srt(vtt) == "Why did the coffee file a police report? It got mugged & robbed!"


def test_parse_srt() -> None:
    srt = """1
00:00:01,000 --> 00:00:03,000
My boss told me to have a good day.

2
00:00:03,500 --> 00:00:05,000
So I went home.
"""
    assert parse_vtt_or_srt(srt) == "My boss told me to have a good day. So I went home."


def test_parse_json3() -> None:
    raw = (
        '{"events":[{"segs":[{"utf8":"How does a penguin "}]},'
        '{"segs":[{"utf8":"build its house?"},{"utf8":" Igloos it together."}]}]}'
    )
    assert parse_json3(raw) == "How does a penguin build its house? Igloos it together."


def test_parse_xml_captions() -> None:
    xml = (
        "<transcript>"
        '<text start="0.5" dur="2.0">Hey &amp; welcome!</text>'
        '<text start="2.5" dur="2.0">It&#39;s a great pun.</text>'
        "</transcript>"
    )
    assert parse_xml_captions(xml) == "Hey & welcome! It's a great pun."


def test_parse_subtitle_file_dispatch(tmp_path: Path) -> None:
    vtt_file = tmp_path / "clip.en.vtt"
    vtt_file.write_text("WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nKnock knock.\n", encoding="utf-8")
    assert parse_subtitle_file(vtt_file) == "Knock knock."

    empty_file = tmp_path / "empty.vtt"
    empty_file.write_text("WEBVTT\n\n", encoding="utf-8")
    assert parse_subtitle_file(empty_file) == ""
