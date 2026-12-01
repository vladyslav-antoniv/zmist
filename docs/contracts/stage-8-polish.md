# Stage 8 contract — polish

Built before stage 7: it holds what the course assignment asks for
(1.0 spec §9 «Roadmap»). Sparkle and signing stay out: they need the
owner's Developer ID.

```
 ConversationHistory ── rows of a space (topic, utterances, minutes, answers, cost, record only)
        │                search: topic or any message text, case-insensitive
        ├─ delete: conversation + its files and screenshots on disk; usage_log rows stay (daily limit)
        └─ open: the conversation; typed questions work (spec §1.1)
 ConversationText ──── "Copy conversation" (utterances) · "Copy with Zmist's answers"
 ConversationExport ── JSON, simple or full (docs/contracts/json-export.md)
 AfterCallSummary ──── Haiku, only on ⌃⌥E or the button on screen 13 (guardrail)
 MaterialRepository.moveToSpace ── a conversation's file joins its space (spec §3.9)
 CostBreakdown ─────── screen 15 complete: channels, answers × model, ≈ per answer, files of this conversation
 UnfinishedConversations ── after a crash: "Restore conversation?" (spec §6.3)
```

## Types

- `HistoryRow { conversation, utteranceCount, answerCount, duration: Duration?, cost: Money, recordOnly }`
- `ConversationHistory.rows(spaceId:matching:) async throws -> [HistoryRow]`
- `ConversationHistory.delete(conversationId:) async throws`
- `ConversationText.plain(_ messages:, otherSideLabel:, includeAnswers:) -> String`
- `ConversationExport.json(_ conversationId:, format: JSONExportFormat) async throws -> Data`
- `AfterCallSummarizer.writeSummary(conversationId:) async throws -> String` — stored in
  `conversations.after_call_summary`, usage step `after_call_summary`
- `MaterialRepository.moveToSpace(fileId:) async throws`
- `UnfinishedConversations.list() / close(_:)`
- Migration v4: `conversations.record_only`, `conversations.after_call_summary`

## Tests

| Test | Bug it catches |
|------|----------------|
| history rows carry utterances, answers, minutes and the cost from `usage_log` | a list that shows 0 for an unknown |
| search finds a word in any case form inside utterances and answers, not only the topic | history search that misses «Захисту» for «захист» |
| deleting a conversation removes its files and screenshots from disk, keeps `usage_log` | orphaned user files; a daily limit undone by deleting |
| plain copy has only utterances; the second copy adds typed questions and answers in time order | answers leaking into the plain copy, or lost |
| JSON simple and full match their golden files byte for byte | a schema that drifts without a version bump |
| the summary is never written without the key or button; it is stored and billed | a paid request without a key press |
| moving a file into the space keeps its pages and re-plans the space's modes | a moved file that breaks the 70,000 budget |
| a moved file already in the space is refused, not duplicated | two copies of one file |
| an unfinished conversation is found after a crash and closed at its last utterance | a conversation recording forever |
