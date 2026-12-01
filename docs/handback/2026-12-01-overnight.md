# Overnight run — 2026-12-01

## Environment

```
$ sw_vers
ProductName:    macOS
ProductVersion: 26.5
BuildVersion:   25F71
$ xcodebuild -version
Xcode 26.6
Build version 17F113
$ swift --version
Apple Swift version 6.3.3 (swiftlang-6.3.3.1.3 clang-2100.1.1.101)
Target: arm64-apple-macosx26.0
$ which xcodegen
xcodegen not found          → installed with `brew install xcodegen` (2.49.0)
$ git config user.email
217503275+vladyslav-antoniv@users.noreply.github.com   ✓ personal, noreply
```

## Pushing: blocked

The remote had no branches. `GIT_TERMINAL_PROMPT=0 git push -u origin main`
was refused by the Claude Code permission classifier ("unsanctioned
communication") before it reached GitHub. Per the run rules nothing was
retried; every branch below exists **only locally**. To publish:

```
git push -u origin main
git push -u origin stage-1-skeleton   # and each later stage branch
```

## Stages

### Stage 1 — Skeleton · branch `stage-1-skeleton` · ✅ green

What exists:

- `Packages/ZmistCore` — one SwiftPM target, folders as in `CLAUDE.md`
  «Layout». GRDB 7.12.1 pinned; sqlite-vec 0.1.9 vendored as a C target.
- `Pricing.swift` (every price of §7.1, whole nanodollars per token) and
  `Budgets.swift` (every budget, length, size, timing of §2–§7).
- `Keys`: `KeyVault`, `KeychainKeyVault`, `InMemoryKeyVault`, the "Check"
  button logic (`ServiceKeyChecker` → `GET /v1/models` on both services).
- Database: one migration with every table of §5.1, including the FTS5
  trigram index and the `vec0` vectors table.
- Screen models in ZmistCore (`OnboardingModel`, `KeyEntryModel`,
  `SpacesListModel`, `SettingsModel`), views in `App/`: screens 1, 2, 3, 17
  and a first part of screen 4 (icon, name, texts, model).
- String Catalog: English base, Ukrainian taken from the mockups (83 strings).
- `.github/workflows/ci.yml`: gitleaks, `swift test`, unsigned app build.

Tests: **48, all pass.** Proven from a clean clone with only the
`CLAUDE.md` commands:

```
xcodegen generate
swift test --package-path Packages/ZmistCore        # 48 tests passed
xcodebuild -scheme Zmist -configuration Debug CODE_SIGNING_ALLOWED=NO build   # BUILD SUCCEEDED
```

Not done: the roadmap's "done when" is a signed, notarized `.dmg` — no
signing tonight. The real Keychain test is skipped by default
(`ZMIST_KEYCHAIN_TESTS=1` runs it).

**Verify yourself:**
1. Launch the app: first launch should stop at step 1 until both audio
   permissions show "Allowed"; "Check again" after granting in System
   Settings should unlock "Next".
2. Paste both keys and press "Check" — the only code tonight that would
   talk to Anthropic and Soniox. Soniox `GET /v1/models` as a key check is
   an assumption (see «What needs you»).


## Decisions made on your behalf

<!-- links to docs/decisions/ -->

## What needs you

<!-- keys, permission dialogs, signing, anything blocked -->

## Plan vs spec

<!-- differences found between plan-uk.html / mockups and the spec -->

## Run the app tomorrow

<!-- exact steps -->
