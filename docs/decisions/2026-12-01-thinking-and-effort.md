# Thinking and effort per request

The spec sets `max_tokens` (120 quick, 30 selection, 600 detailed) but says
nothing about thinking. On the 5.5 models thinking is on by default, and
thinking tokens count against `max_tokens`.

**Chosen** (`ThinkingPolicy` in `Claude/ClaudeRequestEncoder.swift`):

| Request | Model | Setting | Why |
|---------|-------|---------|-----|
| quick, selection, warm-up, summary | Haiku 5.5 | `thinking: {type: "disabled"}` | ~1 s target; 120 / 30 tokens leave no room to think. Allowed at Haiku's default effort (`medium`). |
| detailed | Sonnet 5.5 | `thinking: {type: "between_tools"}`, effort `low` | Turns thinking off on Sonnet 5.5 (`disabled` is a 400 there). |
| detailed | Opus 5.5 | no `thinking`, effort `low` | Opus 5.5 cannot turn thinking off at any effort (400). `low` keeps it short. |

**Risk to measure on the prototype:** on Opus 5.5 some thinking still
happens and counts against the 600-token answer. If `stop_reason` is
`max_tokens` on real questions, raise `Budgets.detailedAnswerMaxTokens` for
Opus or prefer Sonnet. The cost estimate of §7.2 (~$0.08 on Opus) assumes no
thinking.

| Alternative | Against |
|-------------|---------|
| Leave thinking at the defaults | Quick answers would think inside 120 tokens and get cut off |
| Larger `max_tokens` for everyone | Changes a spec number and the cost estimates — your call |

Also decided here: API version `2026-10-21` (current). It forbids
`temperature`, `top_p`, `top_k`; Zmist sends none.

## Default detailed model: Sonnet (day run, 2026-12-01)

A new space now answers in detail with Sonnet 5.5; Opus 5.5 stays a choice
in the space settings, with the note that it thinks before it answers and
costs more. Why: Sonnet can turn thinking off (`between_tools`), so its 600
tokens are all answer; Opus cannot, so part of its 600 tokens and of the
bill goes to thinking, and its tokens cost twice as much (1.0 spec §7.1).
The risk above — Opus hitting `max_tokens` — now affects only spaces that
choose it. 1.0 spec §1.3 and §7.2 say so.
