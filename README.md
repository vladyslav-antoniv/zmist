# Zmist

A native macOS meeting assistant. Zmist listens to a call, shows the
conversation as a chat, and answers questions from **your own files** — with the
page it took the answer from.

*Zmist* (зміст) is Ukrainian for both "meaning" and "table of contents".

- **Two answers on two hotkeys.** A quick one in about a second, a detailed one
  in 5–10 seconds with sources.
- **Answers come from the original pages.** Zmist finds the right pages of your
  PDF, slides or photos and shows which page each claim comes from.
- **Works with Google Meet, Zoom, Microsoft Teams and Slack.** No bot joins the
  call; audio is captured on your Mac.
- **You bring two API keys** (Claude and Soniox). They are stored in the macOS
  Keychain. There is no server.
- **You see what it costs.** Every answer and every conversation shows its
  price.

## How it works

```
 microphone ──┐                       ┌─ quick answer   (Claude Haiku)
              ├─ Soniox ─ live chat ──┤
 call audio ──┘                       └─ detailed answer (Claude Opus / Sonnet)
                                              ▲
 your files ─ text · page images · map · search index (all on your Mac)
```

The cheap model reads your files in full and picks the pages that matter. The
strong model writes the detailed answer from those original pages. Nothing is
cached on the strong model, so a detailed answer costs the same the first time
and the tenth.

## Requirements

- macOS 14.4 or later, Apple silicon
- A Claude API key and a Soniox API key

## Documentation

The full design lives in [`docs/specs/2026-12-01-zmist-1.0/`](docs/specs/2026-12-01-zmist-1.0/index.md).
Rules for contributors and for Claude Code are in [`CLAUDE.md`](CLAUDE.md).

## Privacy

Audio is never stored — only text. Conversations, files, screenshots and the
search index stay on your Mac. Audio goes to Soniox for transcription; text,
page images and screenshots go to Anthropic inside requests.
