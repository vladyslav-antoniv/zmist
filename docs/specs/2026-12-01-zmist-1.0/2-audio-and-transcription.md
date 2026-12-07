# 2. Audio and transcription

```
 microphone (AVAudioEngine)                ── 16 kHz mono ──┐
                                                            ├─ SpeechProvider ─ utterances ─ database ─ chat
 system audio (one Core Audio tap)         ── 16 kHz mono ──┘
```

## 2.1 Capture

- **Microphone** — `AVAudioEngine`, voice processing **off**
  (`Budgets.microphoneVoiceProcessing`): on the first live run, starting it
  silenced the call-audio tap. This channel is "me". A microphone plugged in
  mid-call is followed: a new engine starts on the new device. If it cannot
  start, it is tried once more after `Budgets.microphoneRestartRetryDelay`
  (1 s); then the chat shows "The microphone stopped. Press Stop and start
  again." The recording goes on with the other channel.
- **Loudspeakers.** Without echo cancellation the microphone hears the other
  side. When the Mac plays through its own speakers or a display (HDMI,
  DisplayPort), decided once at «Start», microphone audio is replaced with
  silence while the call-audio channel has a voice and for
  `Budgets.loudspeakerEchoTail` after. With headphones nothing is muted.
- **Call audio** — one Core Audio tap (macOS 14.4+) on all system audio
  except the processes that run at «Start» and are not call apps (browsers,
  Zoom, Microsoft Teams, Slack, Telegram, Discord, WhatsApp). A call opened
  after «Start» is heard: its audio process appears with its first sound.
  This channel is "them". The user never picks a meeting app.
- Known costs:
  - Any app that starts making sound after «Start», and other audio from a
    browser (a video in another tab), is transcribed as "them".
  - On loudspeakers, any such new sound also mutes the microphone, and words
    the user says over the other side are lost.
  - Bluetooth, USB and AirPlay speakers are taken for headphones: the other
    side's voice from them is written down as the user's.
  - The tap stays on the output device chosen at «Start»: plugging in
    headphones mid-call may silence the other side.
- `docs/decisions/2026-12-07-first-live-run-fixes.md` has the evidence.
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
- **«Stop».** Each stream gets the empty end frame and waits for its last
  words at most `Budgets.sonioxFinishTimeout` (5 s), also when sending that
  frame finds the connection gone. A «Stop» pressed while «Start» is still
  opening the streams waits for the start, then stops; a stream or a source
  that opens after «Stop» is closed at once.
- Everything Soniox-specific sits behind `SpeechProvider`, so the service can
  be replaced.

## 2.4 Utterances

- Final tokens become utterances; neighbors from the same channel within a
  short gap are merged.
- Each utterance is written to the database as it is finalized.
- Every ~10 minutes Haiku refreshes a rolling summary of the earlier part of
  the conversation in the background (§4.6).
