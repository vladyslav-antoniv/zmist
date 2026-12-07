# Zmist

A native macOS meeting assistant. Zmist listens to a call, shows the
conversation as a chat, and answers questions from **your own files** — with the
page it took the answer from.

*Zmist* (зміст) is Ukrainian for both "meaning" and "table of contents".
Українською: [README.uk.md](README.uk.md).

![Zmist during a call: the chat on the right, answers with sources](docs/design/screens/07-answers.png)

*A design mockup of the answer screen. All 25 screens are in [`docs/design/screens/`](docs/design/screens/).*

- **Two answers on two keys.** A quick one in about a second, a detailed one in
  5–10 seconds with sources. Every answer ends with a short "in your own words"
  line you can say out loud.
- **Answers come from the original pages.** Zmist finds the right pages of your
  PDF, slides, code or photos and shows which page each claim comes from.
- **Works with Google Meet, Zoom, Microsoft Teams, Slack, Telegram, Discord and
  WhatsApp.** No bot joins the call; audio is captured on your Mac.
- **Screenshots are part of the question.** Capture the screen or a region, and
  the next answer explains what is on it.
- **You bring two API keys** (Claude and Soniox). They are stored in the macOS
  Keychain. There is no server.
- **You see what it costs.** Every answer and every conversation shows its
  price, and a daily limit stops paid requests.

## How it works

```
 microphone ──┐                       ┌─ quick answer    (Claude Haiku)
              ├─ Soniox ─ live chat ──┤
 call audio ──┘                       └─ detailed answer (Claude Sonnet or Opus)
                                              ▲
 your files ─ text · page images · map · search index (all on your Mac)
```

The cheap model reads your files in full and picks the pages that matter. The
strong model writes the detailed answer from those original pages. Nothing is
generated until you press a key.

## Requirements

- A Mac with Apple silicon and macOS 14.4 or later
- Xcode 16 or later (Swift 6) and [Homebrew](https://brew.sh)
- A [Claude API key](https://platform.claude.com) and a
  [Soniox API key](https://console.soniox.com)

There is no signed download yet: you build the app from source.

## Build and run

```sh
git clone https://github.com/vladyslav-antoniv/zmist.git
cd zmist
brew install xcodegen          # once per Mac
xcodegen generate              # creates Zmist.xcodeproj
xcodebuild -scheme Zmist -configuration Debug -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Zmist.app
```

Or open `Zmist.xcodeproj` in Xcode and press Run.

### First launch

1. **Keys.** Paste the Claude key and the Soniox key. Zmist checks each one and
   saves it to the Keychain. You can change them later in Settings (the gear in
   the window, or the Zmist icon in the menu bar).
2. **Permissions.** macOS asks for the microphone, for system audio and for
   screen recording. All three are in System Settings → Privacy & Security.
3. **A space.** Create a space, describe what it is for, and add files.

A local build is signed ad hoc, so macOS treats every rebuild as a new app and
asks for the permissions again. If a rebuilt app hears nothing, reset them and
start it again:

```sh
tccutil reset Microphone io.github.vladyslav-antoniv.zmist
tccutil reset AudioCapture io.github.vladyslav-antoniv.zmist
tccutil reset ScreenCapture io.github.vladyslav-antoniv.zmist
```

### Try it without a call

`open .build/xcode/Build/Products/Debug/Zmist.app --args -ZmistDemoSpeech YES`
replays a written conversation instead of the microphone and Soniox. Answers
still need the Claude key.

## Using it

1. Open a space and press **Start** before or during the call. Your lines appear
   on the right, the other side's on the left.
2. When a question is asked, press a key. Zmist answers the latest question in
   the conversation.
3. Press **Stop**. The conversation stays in the history; you can write a
   summary and export it as JSON.

| Action              | Right hand | Left hand |
|---------------------|------------|-----------|
| Quick answer        | `⌘M`       | `⌥S`      |
| Detailed answer     | `⌘J`       | `⌥F`      |
| Screenshot          | `⌘K`       | `⌥D`      |
| Region screenshot   | `⇧⌘K`      | `⇧⌥D`     |
| Floating panel      | —          | `⌃⌥F`     |
| Summary after a call| —          | `⌃⌥E`     |

The answer and screenshot keys belong to Zmist only while it records. Every
action is also a button in the window. The floating panel shows the words to
say on top of a full-screen presentation.

**Files.** PDF, DOCX, PPTX, XLSX, CSV, TXT, Markdown, source code, JPG, PNG and
HEIC; up to 100 MB each and 50 files in a space. Files are prepared once, when
you add them.

**Sound.** With headphones both sides are heard at once. On loudspeakers Zmist
mutes your microphone while the other side is talking, so their voice is not
written down as yours.

**Share a window, not the whole screen,** if you do not want the other side to
see Zmist.

## What it costs

You pay Anthropic and Soniox directly, with your own keys.

- Transcription: $0.24 per hour of recording (two Soniox streams).
- A quick answer: a fraction of a cent. A detailed answer: a few cents,
  depending on the model and on how many pages it reads.

The window shows the running total of a conversation and the price of each
answer. The daily limit is in Settings.

## Privacy

Audio is never stored — only text. Conversations, files, screenshots and the
search index stay on your Mac. Audio goes to Soniox for transcription; text,
page images and screenshots go to Anthropic inside requests. The keys live in
the macOS Keychain and never leave it except in requests to those two services.

## Development

```sh
swift build --package-path Packages/ZmistCore
swift test  --package-path Packages/ZmistCore      # the logic, no keys needed
xcodebuild -scheme Zmist -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

```
project.yml              XcodeGen spec of the app; the .xcodeproj is generated
App/                     the macOS app target: SwiftUI views, windows, menu bar
Packages/ZmistCore/      everything else: audio, transcription, files, search,
                         the Claude client, answers, costs, storage
docs/specs/              the design; start with 2026-12-01-zmist-1.0/index.md
docs/decisions/          choices made along the way, with their reasons
docs/design/             a mockup of every screen
```

Swift 6 with strict concurrency, SwiftUI and AppKit, GRDB for the database,
sqlite-vec for vector search. Rules for contributors and for Claude Code are in
[`CLAUDE.md`](CLAUDE.md).

## Status

Version 0.1.0, built stage by stage against the
[1.0 design](docs/specs/2026-12-01-zmist-1.0/index.md). Known limits:

- No signed build and no auto-update yet.
- A Bluetooth or USB loudspeaker is taken for headphones, so the microphone is
  not muted there; use the built-in speakers or headphones.
- Do not plug or unplug audio devices in the middle of a call.
- A cut-short answer is marked on the live card only, not in the history.

The full list is in
[`docs/decisions/2026-12-07-first-live-run-fixes.md`](docs/decisions/2026-12-07-first-live-run-fixes.md).
