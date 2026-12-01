# JSON export — two formats

`⌘E` on a conversation, or «JSON» in history. Settings (screen 17) picks the
format. Both are stable: a change that removes or renames a key, or changes
a type, raises `version`. Adding a key does not.

Rules for both: UTF-8; keys sorted; dates in ISO 8601, UTC, whole seconds
(`2026-12-01T09:30:00Z`); `null` where a value is not known, never `0` or
`""` in its place. No audio, no images, no file contents.

## Simple — what was said

```json
{
  "format": "zmist.conversation.simple",
  "version": 1,
  "space": "Навчання",
  "topic": "Захист курсового",
  "startedAt": "2026-12-01T09:30:00Z",
  "endedAt": "2026-12-01T10:17:00Z",
  "messages": [
    { "at": "2026-12-01T09:31:02Z", "who": "them", "label": "Викладач", "text": "А скільки він пропрацює?" },
    { "at": "2026-12-01T09:31:09Z", "who": "zmist", "label": "Quick answer", "text": "Близько чотирьох місяців." }
  ]
}
```

- `who`: `me`, `them` (an utterance), `question` (a typed question), `zmist` (an answer).
- `label`: the space's name for the other side, "Me", "Typed question",
  "Quick answer" or "Detailed answer", in the app's language.

## Full — everything Zmist knows about it

The simple keys (with `"format": "zmist.conversation.full"`), plus:

```json
{
  "conversationId": 12,
  "recordOnly": false,
  "summary": "…" ,
  "costNanodollars": 620000000,
  "messages": [
    { "id": 40, "at": "…", "endedAt": "…", "who": "zmist", "kind": "detailed_answer",
      "label": "Detailed answer", "text": "…", "model": "claude-sonnet-5-5",
      "sources": [ { "file": "Пояснювальна записка.pdf", "page": 13 } ], "questionId": 39 }
  ],
  "files": [ { "name": "Вимоги 2026.pdf", "format": "pdf", "pages": 6, "mode": "reads_in_full" } ],
  "attachments": [ { "kind": "screenshot", "at": "…", "usedByMessageId": 40 } ],
  "usage": [ { "step": "detailed_answer", "model": "claude-sonnet-5-5", "at": "…",
               "inputTokens": 9000, "cacheReadTokens": 0, "cacheWriteTokens": 0,
               "outputTokens": 400, "audioMilliseconds": 0, "priceNanodollars": 22000000 } ]
}
```

- `kind`: `utterance`, `typed_question`, `quick_answer`, `detailed_answer`.
- `summary`: the after-call summary, `null` if none was written.
- Money is whole nanodollars (`docs/decisions/2026-12-01-database-schema.md`).
- `cacheWriteTokens` is the 5-minute and 1-hour writes together.
