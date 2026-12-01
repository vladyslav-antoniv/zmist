# Stage 2 contract — sound and text

Types and protocols are in the code; this file lists how they fit and the
tests that must exist, each with the bug it catches.

```
 AudioSource(me) ─┐                                   ┌─ SpeechEvent ─ UtteranceAssembler ─ UtteranceStore (DB, at once)
                  ├─ VoiceActivityGate ─ SpeechStream ┤
 AudioSource(them)┘   (drops silence)    (Soniox)      └─ LiveUtterance ─ chat
```

- `AudioSource` — one per channel, 16 kHz mono `Int16`. `MicrophoneSource`
  (AVAudioEngine, voice processing) and `CallAudioSource` (Core Audio process
  taps) are compiled, not exercised.
- `VoiceActivityGate` — pure: chunks in, chunks to send out, plus "speech
  ended" so the stream can ask Soniox to finalize.
- `SpeechProvider` / `SpeechStream` — `SonioxSpeechProvider` over a
  `WebSocketConnector`. Soniox's own stream reconnect (`enable_reconnect`,
  `seq`, `last_request`) is used; the 60-second outbox resends what the server
  did not get. If the reconnect is refused, a new stream starts and the audio
  after the last final word is resent.
- `UtteranceAssembler` — pure: speech events in, final utterances and the
  live line out; merges same-channel neighbors within `utteranceMergeGap`.
- `TranscriptRecorder` — writes each final utterance through `UtteranceStore`.
- `RollingSummarySchedule` — pure: when to refresh, which utterances to fold.

## Tests

| Test | Bug it catches |
|------|----------------|
| gate: silence produces nothing | silence is sent and billed as bandwidth |
| gate: voice opens with pre-roll | first syllable cut off |
| gate: a click shorter than the minimum is dropped | noise opens the gate |
| gate: hangover then "speech ended" once | finalize sent mid-word, or never |
| messages: start request has model, s16le, 16 kHz, mono, reconnect on, no `api_key` | key leaks into a message body; wrong audio format |
| messages: context is cut to `sonioxContextMaxCharacters` | Soniox refuses a long space description and the call has no text |
| messages: response parsing — tokens, `seq`, `<end>`, `<fin>`, finished, error types | a field rename turns errors into silence |
| outbox: a pong confirms and drops messages sent before its ping | memory grows for the whole call |
| outbox: resend starts at `last_request + 1` | duplicated or missing audio after a reconnect |
| outbox: never more than 60 s of audio | memory grows during a long outage |
| timeline: stream time maps back to capture time across gate gaps | utterance times drift after every pause |
| session: a drop mid-utterance reconnects, resends, completes the utterance once | the guardrail "complete, not duplicate" |
| session: a refused reconnect opens a new stream and resends audio after the last final word | text lost when Soniox refuses the reconnect |
| session: 401 → `invalidKey`, 402 → `balanceEmpty`, no retry | retry loop on a bad key |
| session: `connection_replaced` on the old socket is ignored | a false error banner after a good reconnect |
| stream: rollover before 300 minutes keeps every word once | words lost or doubled at the 5-hour mark |
| assembler: same-channel neighbors within the gap merge; across channels they do not | a sentence split in two bubbles; two speakers glued |
| assembler: provisional text is shown but never stored | a guess written to history |
| recorder: kill mid-stream, reopen — every final utterance is there, only the open one is lost | the guardrail "written as it arrives" |
| summary schedule: refresh every 10 minutes, fold only what left the verbatim window | summary refreshed on every utterance (cost) or never |
