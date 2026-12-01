# 9. Roadmap

Stages are built in order and released together as 1.0. A stage is done when
its check passes.

| Stage             | What is built                                                                                   | Done when                                                                                  |
|-------------------|-------------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------|
| 1. Skeleton       | Xcode project, `ZmistCore` package, signing and notarization in CI, Keychain, first-launch flow | A signed `.dmg` opens on a clean Mac with no warning                                       |
| 2. Sound and text | Process taps, microphone, Soniox, live chat, reconnects                                         | 20 minutes of a Meet and a Zoom call: both channels in the chat; a network drop loses no text |
| 3. Answers        | Quick and detailed from the conversation and a screenshot, streaming, hotkeys, meter, limit     | Quick starts streaming within 1.5 s; `usage` matches the Anthropic console                 |
| 4. File core      | Spaces, ingestion, visual pages, descriptions, map, «reads in full», Haiku cache, page selection, source chips and preview | The evaluation (§4.8) passes at 95%; cache writes on the detailed model are 0 |
| 5. Screenshots    | Whole screen without the panel, region, paste, floating panel                                   | A screenshot of a slide yields a correct answer about its diagram                          |
| 6. Search         | Word index and vectors, «searched» mode, safety net, "Wider", file mid-call                     | The same evaluation over 1,200 pages is no worse than for a small file                     |
| 7. Work tools     | Jira, Confluence, Figma through MCP, read-only                                                  | A question about a ticket returns its status with a link                                   |
| 8. Polish         | Every edge case in §6.3, history with search, costs, JSON, Sparkle                              | Every row of §6.3 reproduced by hand                                                       |
| Release 1.0       | A real one-hour call; README with key setup                                                     | A new user installs and makes a first call in 5 minutes                                    |

Order: stage 8 is built before stage 7, because it holds what the course
assignment asks for (history, after the call, export, costs, edge cases).
Sparkle and signing in stage 8 wait for the owner's Developer ID.

## 9.1 To prove on a prototype first

- Process taps catch the audio of Chrome, Safari and Arc (browser audio comes
  from helper processes).
- ~~The real cost of two Soniox streams when silence is not sent.~~ Answered
  from Soniox's docs: an open stream is billed in full (§2.3 «Billing»).
- Echo cancellation is enough without headphones.
- Page selection fits in one second, and how often it hits.
- The trigram word index on Ukrainian case forms.
- EmbeddingGemma 2 through Core ML on Ukrainian questions; Ukrainian in Apple
  Vision.
- How much 5–6 page images add to the upload time of a detailed request.
- `⌃⌥` hotkeys do not collide with common window managers.
