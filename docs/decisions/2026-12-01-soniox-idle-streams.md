# Soniox: closing a stream during a long silence (not built)

## The fact

Soniox bills a real-time stream for the whole time it is open:

> "You are charged for the full stream duration, not just the audio
> processed."
> — `https://soniox.com/docs/stt/rt/connection-keepalive`, read 2026-12-01

Price: "Real-time streaming is $0.12/hour and async file transcription is
$0.10/hour." — `https://soniox.com/pricing`, read 2026-12-01.

Zmist opens two streams for the whole call, so a one-hour call costs $0.24 in
transcription, however much of it is silence. 1.0 spec §2.3 «Billing» and
§7.1–7.2 now say so. The cost meter already counted it this way
(`RecordingSession.recordTranscriptionUsage`, test
`aClosedSonioxStreamIsBilledForItsWholeDuration`).

## The one lever left

Close a channel's stream after a long silence and open a new one when the
voice-activity gate hears speech again. The microphone channel is the
candidate: in a lecture or a defense the user is silent most of the time.
The other side's channel talks most of the call, so the saving there is small.

```
 speech ──► stream open ──► silence > N s ──► close stream (bill stops)
                                                 │
 speech again ◄── new stream open ◄── gate hears voice; audio is buffered
```

Soniox helps with the reopen: "You can open a connection before you need
it, and send the start request later. A stream then starts the moment audio
is ready, without waiting for the connection to open." (same keepalive page).
Whether a held connection *before* the start request is billed is **not
stated** there — to confirm with Soniox before building.

## What it risks

| Risk | Why | Mitigation |
|------|-----|------------|
| Lost first word | The gate fires after the voice starts; the new stream needs its start request first | The gate already keeps a pre-roll (`Budgets.gatePreRoll`); hold it, plus the audio until the stream is ready, and send it first |
| Reconnect latency | A new WebSocket needs a TLS handshake before the start request; text appears later. Not measured | Hold a ready connection (above) |
| Lost context | A new stream forgets speaker labels, language tracking and the prompt | Resend the space's context in the start request (already done on every start) |
| Concurrency limit | Each held connection counts against the connection limit | Two channels, one held connection each — far under the limit |
| A second code path to test | Close/reopen next to reconnect and rollover | Same fake socket and manual clock as the reconnect tests |

## Options

| Option | For | Against |
|--------|-----|---------|
| Keep both streams open (chosen for 1.0) | Simple; nothing lost; matches the tested reconnect and rollover | $0.24 per hour of call, silence included |
| Close the microphone stream after 60 s of silence | Saves most of the microphone stream in a lecture-style call (at most $0.12/h) | The risks above; saves little in a dialogue |
| Close both streams after 60 s of silence | Saves during long pauses on both sides | The other side's first words after a pause are the question — the worst place to lose one |

**Chosen: keep both streams open; do not build the lever today.** At $0.24
an hour the saving is at most $0.12 an hour (one stream) and only in
one-sided calls.
Build it when real calls show long one-sided silence and after Soniox
confirms how a held connection is billed. Changing this is a spec change to
§2.3.
