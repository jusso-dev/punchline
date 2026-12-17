# Punchline

A native **SwiftUI iOS 27** joke vault with `SwiftData` persistence (local-only by default, with optional **iCloud / CloudKit sync**), an **iOS Share Sheet Extension** (with background video-URL transcription & local notifications), **on-device ML theme & word search**, **Apple Intelligence (`FoundationModels`)** auto-tagging/extraction, and a **Video-to-Joke** transcription pipeline.

## Features

- **Save & Organize Jokes**: Plain text jokes or structured **Setup + Punchline** jokes with tap-to-reveal cards and full-screen **Tell Mode**.
- **Favorites, Themes & Tags**: Star your best material, browse by curated comedy themes, and create color-coded custom tags.
- **On-Device ML Word & Theme Search**:
  - Exact word, lemmatized term, tag, and theme matching.
  - On-device semantic embeddings (`NaturalLanguage.NLEmbedding`) cached per joke so searching for concepts like `"workplace"` or `"wedding toast"` surfaces related jokes even when those exact words don't appear in the joke.
  - Optional Apple Intelligence (`FoundationModels`) theme query expansion and one-tap **Auto-Tag & Theme**.
- **iOS Share Sheet Extension**: Share text from Messages, Safari, Reddit, or Notes straight into Punchline via the shared App Group (`group.dev.jusso.punchline`) SwiftData store, with instant Favorite, Theme, and Tag controls. Sharing a video URL offers one-tap handoff into the app's Video Importer (`punchline://import?url=...`).
- **Video-to-Joke Import**:
  - **Local Videos (Photos / Files)** & **Direct Media URLs (`.mp4`, `.mov`, `.m4a`)**: Audio extracted via `AVFoundation` and transcribed 100% on-device via iOS 27 `SpeechAnalyzer` + `SpeechTranscriber`.
  - **YouTube Links**: Best-effort public caption track fetching over `URLSession`.
  - **Joke Extraction**: Uses on-device `FoundationModels` (`@Generable`) with a deterministic fallback to strip intro/outro filler and extract structured joke drafts.

---

## Building Locally

Requires **Xcode 27+** (iOS 27 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open Punchline.xcodeproj
```

Or build & test from the CLI:

```bash
xcodebuild -project Punchline.xcodeproj -scheme Punchline \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

> **Physical Device Signing**: Open `Punchline.xcodeproj` in Xcode and choose your Apple Development Team under **Signing & Capabilities** for both `Punchline` and `PunchlineShareExtension`.

---

## How Video-Link -> Transcribe -> Find Joke Works

| Source | On-Device? | Pipeline |
| :--- | :--- | :--- |
| Local video (Photos / Files) | Yes | `AVURLAsset` audio export -> `SpeechAnalyzer` -> `FoundationModels` |
| Direct media URL (`.mp4`/`.mov`/`.m4a`) | Yes | `URLSession` download -> `AVURLAsset` -> `SpeechAnalyzer` -> `FoundationModels` |
| YouTube URL | Best-Effort | Fetch public `captionTracks` -> `FoundationModels` (falls back to backend if captions disabled or bot-gated) |
| TikTok / Instagram Reels / X / Reddit | Companion Backend | `POST /extract` -> `yt-dlp` + Whisper/Deepgram + LLM extraction |

### Optional Companion Backend Contract

A ready-to-run FastAPI companion service (`yt-dlp` + Whisper + optional LLM joke extraction, Bearer auth, rate limiting, and SSRF protection) is included in [`backend/`](backend/README.md).

Configure your backend URL (and optional Bearer token) inside **Settings -> Optional Video Extractor Backend**. Punchline sends:

```http
POST /extract
Content-Type: application/json
Authorization: Bearer <optional-token>

{
  "url": "https://www.tiktok.com/@comedian/video/123456"
}
```

Expected JSON response (return `jokes`, `transcript`, or both — if only `transcript` is returned, Punchline runs its on-device joke extractor automatically):

```json
{
  "transcript": "Full spoken transcript of the clip...",
  "jokes": [
    {
      "title": "Short Joke Title",
      "fullText": "The complete extracted joke text.",
      "setup": "Optional setup line",
      "punchline": "Optional punchline",
      "themes": ["Observational"],
      "tags": ["standup", "clean"]
    }
  ]
}
```
