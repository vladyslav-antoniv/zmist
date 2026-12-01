# Reading the system-audio permission

macOS has no public API that says whether an app may record other apps'
audio (`kTCCServiceAudioCapture`, "Screen & System Audio Recording"). A
denied process tap does not fail: it delivers silence. Onboarding must still
say "Allowed" or "Missing" (1.0 spec §2.2 «Permissions»).

**Chosen: ask the private TCC framework (`TCCAccessPreflight`,
`TCCAccessRequest`) through `dlopen`/`dlsym`, behind
`SystemAudioPermissionProbe`. If the symbols are missing, the state reads as
"not asked" and the first recording triggers the system prompt.**

| Option | For | Against |
|--------|-----|---------|
| Private TCC calls via `dlsym` (chosen) | Exact answer, before any recording; used by open-source tap recorders | Private API: may change in a macOS update. Not an App Store problem (Zmist ships outside it); notarization does not check it |
| Probe tap: record briefly and look for non-zero samples | Public API only | Silence is also what a granted tap returns when nothing plays — cannot tell "denied" from "quiet" |
| Do not show the state; trust the prompt | Simplest | Onboarding cannot block a missing permission, which the spec requires |

Not exercised tonight (no permission dialogs can be clicked). On the
prototype list: confirm the return codes (0 granted, 1 denied) on macOS 14.4,
15 and 26.
