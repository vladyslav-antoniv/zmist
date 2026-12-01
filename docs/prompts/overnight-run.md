# Overnight run — 2026-12-01

Paste everything below the line into Claude Code, started in this repository.

---

You are working **unattended** tonight on Zmist. Vladyslav is asleep. Nobody
will answer a question or approve a prompt until morning. Your job is to build
as much of Zmist 1.0 as can be built and proven without a human, in the order
of the roadmap, and to leave a report he can act on in ten minutes.

## 1. Read first, in this order

1. `CLAUDE.md` — the guardrails and the way of working.
2. `docs/specs/2026-12-01-zmist-1.0/index.md`, then **every** section file
   `1-…` to `9-…`. §3 «File core» and §4 «Answers» are the foundation: read
   them twice.
3. `docs/design/README.md`, then **look at every image** in
   `docs/design/screens/`. They are the screens you build.
4. `docs/design/plan-uk.html` is the full design document in Ukrainian. Do not
   read it top to bottom. Search it when the spec leaves a question open — it
   explains every control on every screen and the reasoning behind each
   decision.

Where the plan and the spec differ, the spec wins. Write the difference down in
the report.

## 2. Tonight's rules

These override `CLAUDE.md` for this session only, and only where they conflict.

- **Never wait.** For a *hard stop* decision, write
  `docs/decisions/2026-12-01-<topic>.md`: the options, the trade-offs, the one
  you chose and why. Then continue. He will veto in the morning.
- **Contract first still holds.** For each module: protocols and types plus the
  list of tests come first, as their own commit. You approve your own contract
  tonight.
- **Commit and push are allowed tonight.** One branch per roadmap stage, each
  branched from the previous one: `stage-1-skeleton`, `stage-2-sound-and-text`,
  `stage-3-answers`, `stage-4-file-core`, and so on. Small commits, one concern
  each. Never commit to `main`. Never force-push. Never rewrite history.
- **Before the first commit** run `git config user.email`. It must contain
  `vladyslav-antoniv` and end with `@users.noreply.github.com`. If not, stop
  and write why in the report. Do not change git identity.
- **Pushing:** `GIT_TERMINAL_PROMPT=0 git push -u origin <branch>`. If `main`
  is not on the remote yet, push `main` first, unchanged. If a push fails, try
  once more, then stop pushing for the night: keep committing locally and say
  so in the report.
- **No AI attribution** in commits, code, docs.
- **You have no API keys.** Do not ask for them, do not invent them, do not
  call Soniox or the Claude API tonight. Build the real clients completely —
  request building, streaming parsing, error mapping, retries — and test them
  against hand-written fixtures and fakes behind `SpeechProvider`,
  `AnswerProvider` and `Embedder`.
- **You cannot click a macOS permission dialog.** Do not launch the app and
  wait for one. Build and unit-test only: `swift build`, `swift test`,
  `xcodebuild build`. Code that needs a permission (microphone, system audio,
  screen recording) is written behind a protocol and compiled, not exercised.
- **No signing tonight.** Build with `CODE_SIGNING_ALLOWED=NO`. No
  notarization, no Sparkle keys, no CI secrets. A CI workflow that builds and
  tests is welcome; anything that needs a secret is left as a documented step.
- **Dependencies:** only the ones pinned in `CLAUDE.md`. Tooling: XcodeGen is
  allowed (`brew install xcodegen` if `which xcodegen` finds nothing). Anything
  else — write a decision file and take the route with no new dependency.
- **Blocked?** A missing tool, a build error you cannot fix in three attempts,
  a command the sandbox denies: write it in the report and move to the next
  item that does not depend on it. Never loop on the same failure.
- **Stay inside this repository folder.** Touch nothing else on the Mac.
- **No personal data in fixtures.** Generate test PDFs, slides and images in
  code; write test texts yourself.

## 3. First five minutes

Run `sw_vers`, `xcodebuild -version`, `swift --version`, `which xcodegen` and
put the output at the top of the report. If Xcode is missing, do package-only
work (`Packages/ZmistCore`) and skip the app target.

Create the report now: `docs/handback/2026-12-01-overnight.md`. Update it at
the end of **every** stage, so progress survives a context reset. At the start
of every stage, re-read «Core guardrails» in `CLAUDE.md` and your own report.

## 4. What to build

Follow 1.0 spec §9 «Roadmap», stage by stage. For each stage: branch →
contracts and test list → implementation → tests green → report section →
push. **A stage with a red test is not done; do not start the next one.**
Stages 1–4 are tonight's target. Go on to 5–8 only if 1–4 are green.

### Stage 1 — Skeleton

- Layout exactly as in `CLAUDE.md` «Layout». `project.yml` for XcodeGen is
  committed; the generated `.xcodeproj` is ignored. Update «Commands» in
  `CLAUDE.md` in the same commit.
- App target `Zmist`: macOS 14.4, Swift 6 language mode, strict concurrency,
  hardened runtime, not sandboxed. `Info.plist` usage strings for the
  microphone and audio capture. Bundle identifier is a decision file.
- `Pricing.swift` and `Budgets.swift` with every number from the spec (§3.5,
  §4, §7.1). No number appears anywhere else.
- `Keys`: `KeyVault` protocol, Keychain implementation, in-memory fake.
- Database: GRDB, one migration creating every table in §5.1; a test that
  migrates an empty database and round-trips a row in each table.
- String Catalog: English base, Ukrainian from the mockups.
- UI: screens 1–3 and 17 (first launch, permission missing, spaces, settings)
  with real navigation and fake data sources.
- GitHub Actions: build and test on a macOS runner, no signing.
- Done when: `swift test` and `xcodebuild build` pass from a clean clone
  following only the commands in `CLAUDE.md`.

### Stage 2 — Sound and text

- `AudioCapture`: protocols for the two channels; implementations with
  `AVAudioEngine` (voice processing on) and Core Audio process taps for
  browsers, Zoom, Teams, Slack. Compiled, not exercised.
- A voice-activity gate as pure logic, with tests on synthetic buffers.
- `Transcription`: `SpeechProvider`; the Soniox client — message encoding and
  decoding, context terms, keepalive, the 60-second resend buffer, reconnect,
  stream rollover before 300 minutes. All of it tested against a fake socket,
  including "a drop mid-utterance completes the utterance, does not duplicate
  it".
- `Transcript`: merging neighbors, **writing each utterance to the database as
  it is finalized** (test: kill the store mid-stream, reopen, nothing but the
  open utterance is lost), the rolling-summary schedule.
- UI: screens 5, 6, 16 driven by a fake `SpeechProvider` that replays a
  scripted conversation.

### Stage 3 — Answers

- `Claude`: request builder, SSE stream parser, `usage` parsing, error mapping
  (invalid key, empty balance, overloaded, rate limit), one automatic retry.
- `Answers`: quick answer and detailed answer from the conversation and a
  screenshot, exactly as laid out in §4.5. Cancellation; a second key press
  cancels the first.
- `Costs`: `CostMeter` fed only by `usage`; the daily limit with the 80% and
  100% states.
- `Hotkeys`: both-hands table from §6.2, conflict check.
- Guardrail tests, each one must be able to go red:
  - a detailed request contains no `cache_control` anywhere;
  - a parsed detailed `usage` with a cache-write token fails the test;
  - the quick-answer and page-selection requests have a byte-identical prefix
    up to the second cache breakpoint;
  - a Haiku request estimated above 100,000 input tokens is refused before it
    is sent;
  - no answer request is built without a key press event.
- UI: screens 7, 11, 12, 15.

### Stage 4 — File core

This is the part that must be right. Re-read §3 and §4 before starting.

- `FileIngestion`: the nine steps of §3.3 for PDF, scanned PDF, TXT, MD, DOCX,
  PPTX, CSV, images and pasted text. SHA-256 de-duplication. Resume after a
  restart. Deleting a file removes everything in §3.2.
- Visual page detection as in §3.4, tested on generated pages: text only,
  text with a diagram, a picture only, a ruled table.
- Descriptions and the map go through `AnswerProvider`; token counting through
  its own protocol. Tests use fakes; the real calls are written and compiled.
- File modes and the 70,000 budget (§3.5): automatic filling in the order
  added, a manual switch that is refused when it does not fit, pages that can
  be switched off.
- `SearchIndex`: chunks that never cross a page, the header line, FTS5 with the
  trigram tokenizer, sqlite-vec, reciprocal rank fusion. `Embedder` is a
  protocol; tonight a deterministic fake is enough, with the Core ML
  implementation written but not required to run.
- `Answers`: page selection (§4.2) and the detailed answer from original pages
  (§4.3) — selection ∪ search top 3, the neighbor page, the ~10,000-token
  ceiling, visual pages with their image, at most one tool round, "Wider".
- Source chips, the source preview, "How the answer was built" from
  `usage_log`.
- Fixtures for every scenario in the plan (small PDF, 40 slides, 150 pages,
  1,200 pages, photos only, a scan, text files, pasted text, a file mid-call),
  each generated in code, each with a test for the expected weight class and
  mode.
- The evaluation harness of §4.8: the 30-question format, a runner, and a
  command to run it with real keys. It cannot produce a real score tonight —
  say so.
- UI: screens 4, 9, 18–27.

### Stages 5–8

Only after 1–4 are green. Same procedure. Stop cleanly at a stage boundary
rather than leaving a stage half done.

## 5. The report

`docs/handback/2026-12-01-overnight.md`, in English, short:

- Environment output.
- For each stage: what exists, how many tests and that they pass, the commands
  that prove it.
- Every decision you made on his behalf, as links to `docs/decisions/`.
- **What he must verify himself** — one or two things per stage.
- **What needs him**: API keys, permission dialogs, signing, anything blocked.
- Differences found between the plan and the spec.
- The exact steps to run the app tomorrow and paste the two keys.

When you finish — or when you stop for any reason — your last message to him is
in Ukrainian: what is done, what is not, and the first thing he should do.
