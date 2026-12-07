# Soniox: their stream reconnect, ping instead of keepalive

The spec (1.0 §2.3) asks for a keepalive, a 60-second resend buffer and a
reconnect that completes the open utterance without duplicating it. Soniox's
current WebSocket API (read on 2026-12-01 at docs.soniox.com) offers more:

- `enable_reconnect`: after a drop the client reconnects to the same stream;
  the server replays the responses after `last_seq` and reports how many
  client messages it received (`last_request`).
- `ping`/`pong`: a pong proves the connection is alive and that the server
  has every message sent before the ping.

**Chosen: use both.** Ping every 5 s (a quarter of the 20-second idle
timeout, as Soniox advises); a pong later than 5 s means the connection is
lost. Reconnect with Soniox's own mechanism for up to 10 s; if it is refused
or the window passes, open a new stream and resend the audio after the last
final word (`final_audio_proc_ms`). The 60-second buffer is still kept.

| Option | For | Against |
|--------|-----|---------|
| Soniox reconnect + new-stream fallback (chosen) | Nothing lost or repeated when reconnect works; one stream, one bill | Two recovery paths to test (both are) |
| New stream on every drop | One path | Re-transcribes the open utterance every time; a second stream is billed while the first idles out |
| Keepalive only, as the spec says | Simplest | A silent drop is noticed only when Soniox closes the idle stream, 20 s later |

Spec change needed: §2.3 «Reconnect» should name Soniox's reconnect and the
ping. Not edited tonight — the spec is yours.
