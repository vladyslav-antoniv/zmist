# 2. Audio and transcription

```
 microphone (AVAudioEngine, echo cancellation) ── 16 kHz mono ──┐
                                                                ├─ SpeechProvider ─ utterances ─ database ─ chat
 call apps (Core Audio process taps)           ── 16 kHz mono ──┘
```

## 2.1 Capture

- **Microphone** — `AVAudioEngine` with voice processing on, so the other
  side's voice coming from the speakers is suppressed. This channel is "me".
- **Call audio** — Core Audio process taps (macOS 14.4+) on the processes of
  browsers, Zoom, Microsoft Teams and Slack, all at once. This channel is
  "them". The user never picks a meeting app.
- Known cost of "all at once": other audio from a browser (a video in another
  tab) is transcribed as "them".
- Why taps and not ScreenCaptureKit: Apple recommends taps when only audio is
  needed; the permission is the lighter "system audio recording"; nothing is
  installed.

## 2.2 Permissions

- First launch asks for the microphone and system audio recording. Zmist does
  not let the user past onboarding without them: the first call would be empty.
- Screen recording is asked at the first screenshot, not before.
- Permissions are re-checked before every recording.

## 2.3 Soniox

- Model `stt-rt-v6` over WebSocket, one stream per channel.
- **Context.** Names and terms from the space (file titles, headings, the
  description) are sent as Soniox context so that rare words are spelled right.
- **Silence is not sent.** A local voice-activity gate drops silence; a ping
  every 5 s holds the connection (Soniox closes an idle stream after 20 s) and
  proves it is alive.
- **Billing.** Soniox bills a stream for the whole time it is open, not for
  the audio sent: "You are charged for the full stream duration, not just the
  audio processed." (docs.soniox.com, «Connection keepalive»,
  `https://soniox.com/docs/stt/rt/connection-keepalive`, read 2026-12-01).
  Both streams are open for the whole call, so a call costs about 2 × its
  length at the hourly price (§7.1). Not sending silence saves bandwidth, not
  money. The one lever left is closing a stream during a long silence:
  `docs/decisions/2026-12-01-soniox-idle-streams.md`, not built.
- **Reconnect.** Up to 60 s of audio is kept in memory and resent after a
  drop. An unfinished utterance is completed, not duplicated.
- **Long calls.** A stream lasts at most 300 minutes; Zmist opens a new one
  before that, unnoticed.
- Everything Soniox-specific sits behind `SpeechProvider`, so the service can
  be replaced.

## 2.4 Utterances

- Final tokens become utterances; neighbors from the same channel within a
  short gap are merged.
- Each utterance is written to the database as it is finalized.
- Every ~10 minutes Haiku refreshes a rolling summary of the earlier part of
  the conversation in the background (§4.6).
