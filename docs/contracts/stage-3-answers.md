# Stage 3 contract — answers

```
 KeyPress ─▶ AnswerCoordinator ─▶ ConversationWindow (summary + last 5 / 10 min)
                 │                 HaikuPromptLayout (quick, selection: one prefix)
                 │                 DetailedPromptLayout (no cache_control)
                 ▼
            RequestGuard (cache only on Haiku, Haiku ≤ 100k) ─▶ AnswerProvider (ClaudeClient)
                 │                                                  │ SSE → AnswerEvent
                 ▼                                                  ▼
            AnswerCard (chat) ◀──────────────────────────── usage ─▶ usage_log ─▶ CostMeter ─▶ DailyLimit
```

- `ClaudeRequest` / `ContentBlock` — what Zmist sends; `ClaudeRequestEncoder`
  writes the JSON (`anthropic-version: 2026-10-21`).
- `AnswerProvider` — `ClaudeClient` over `HTTPTransport`: SSE parsing,
  `usage` (with the 5-minute / 1-hour cache-write split), error mapping, one
  automatic retry before any text arrived.
- `TokenCounter` — `count_tokens`, used by stage 4.
- `AnswerCoordinator` — one per conversation; turns a `KeyPress` into a card;
  a second press of the same kind cancels the first; Esc stops.
- `CostMeter` — sums `usage_log`; `DailyLimit` — normal, warning at 80 %,
  reached at 100 %; "double it" lasts until midnight.
- `HotkeyConflicts` — duplicates, the Teams/Zoom mute keys, system keys.

Decisions taken here (report «Stage 3»): quick and selection run Haiku with
thinking off; the detailed answer runs Opus at effort `low` (thinking cannot
be turned off on Opus 5.5) and Sonnet with `between_tools`.

## Tests

| Test | Bug it catches |
|------|----------------|
| guard: a detailed request with `cache_control` anywhere is refused before sending | the "no cache on Opus/Sonnet" guardrail |
| encoder: no `cache_control` string in any encoded detailed request | a breakpoint slipping in through a shared block |
| usage: a detailed `usage` with one cache-write token fails the answer | the same guardrail, measured |
| layout: quick and selection requests are byte-identical up to the second breakpoint | the shared cache is written twice |
| guard: a Haiku request estimated above 100,000 tokens is refused, counted weights used where known | a 5× bill |
| coordinator: a whole scripted call with questions produces no answer request without a key press | the "nothing without a key press" guardrail |
| SSE: text, citations, thinking with signature, tool use, `usage` split by TTL | a field rename turns cost into zero |
| SSE: a stream without `usage` is `usageMissing`, not $0 | unknown ≠ zero |
| client: 401, 402, spend cap, 429, 529, mid-stream `overloaded_error` map to typed errors | wrong banner, or a retry on a bad key |
| client: one retry on 529 before text; no retry after text arrived | double-billed or duplicated text |
| coordinator: no utterance from the other side → "I don't see a question" with no request | paying for an empty question |
| coordinator: a second quick press cancels the first | two answers racing into one card |
| coordinator: a failed answer leaves recording untouched and shows the reason | a failed answer stops the call |
| coordinator: every finished request writes `usage_log` and the answer row | cost meter blind to answers |
| meter: groups transcription, quick, detailed, preparation; today's sum | wrong breakdown on screen 15 |
| limit: 80 % warning, 100 % reached, doubling lasts until midnight | silent overspend |
| hotkeys: duplicates and ⌘⇧M / ⌘⇧A are conflicts | muting Teams by asking a question |
