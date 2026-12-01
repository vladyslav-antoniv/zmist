# 6. UI

Zmist lives in a narrow side panel next to the meeting window; every screen is
designed for that width. UI strings: English base, Ukrainian localization.

## 6.1 Screens

| #  | Screen                    | Purpose                                                                 |
|----|---------------------------|-------------------------------------------------------------------------|
| 1  | First launch              | Permissions, two API keys with a "Check" button, first space            |
| 2  | Permission missing        | Says which one and opens the right System Settings pane                 |
| 3  | Spaces (main)             | Icon + name + gear. Row → new conversation; gear → space settings       |
| 4  | Space settings            | Icon, name, description, "about me", materials, model, switches, duplicate, delete |
| 5  | New conversation          | Topic, "add to this conversation", start; past conversations below      |
| 6  | During a call             | Live chat, cost meter, input field                                      |
| 7  | Answers                   | Quick and detailed cards with source chips                              |
| 8  | Screenshot                | Thumbnail attached to the next answer                                   |
| 9  | File mid-call             | Drop zone, file card with state                                         |
| 10 | Floating panel            | Three lines over a full-screen presentation                             |
| 11 | Something went wrong      | One banner in the chat per problem; recording continues                 |
| 12 | Daily limit               | "Double it?" banner with consequences                                   |
| 13 | After the call            | Summary on request (`⌃⌥E` or the button); "Copy conversation", "Copy with Zmist's answers", JSON; the conversation's files with "Into the space" |
| 14 | History                   | Conversations of the space with search; open, JSON, delete              |
| 15 | Costs                     | Four rows: transcription, quick, detailed, file preparation             |
| 16 | Menu bar                  | Recording state, stop, screenshot, settings                             |
| 17 | Settings                  | Keys, hotkey hands, daily limit, JSON format, screenshots, privacy      |
| 18 | Materials — empty         | Drop zone, "Add files", "Paste text", formats line                      |
| 19 | Materials — processing    | Step named in plain words, cancel, preparation cost                     |
| 20 | Materials — ready         | «Reads in full» meter, mode and switch per file, price of one question  |
| 21 | File — pages              | What the models see: page type, weight, description (edit, redo), page switch |
| 22 | File — map                | The map; "Refresh map"                                                  |
| 23 | Paste text                | Name, text, live weight                                                 |
| 24 | Source preview            | The original page with the quote highlighted                            |
| 25 | How the answer was built  | Each step with time, tokens and price, from `usage_log`                 |

## 6.2 Hotkeys

| Action            | Right hand | Left hand |
|-------------------|------------|-----------|
| Quick answer      | `⌘M`       | `⌃⌥A`     |
| Detailed answer   | `⌘⇧J`      | `⌃⌥D`     |
| Full screenshot   | `⌘⇧L`      | `⌃⌥S`     |
| Region screenshot | `⌥⌘L`      | `⌃⌥X`     |
| Floating panel    | —          | `⌃⌥F`     |
| Summary           | —          | `⌃⌥E`     |

In the window: `⌘R` record, `⌘K` switch space, `⌘N` new conversation, `⌘L`
input field, `Enter` / `⌘Enter` typed question, `⌘V` paste, `Esc` stop the
answer, `⌘O` add files, `⌘F` search, `⌘E` export, `⌘,` settings.

A setting picks "both hands", "right" or "left"; a change applies at once,
without a relaunch. Every key can be changed; conflicts are checked. `⌘⇧M` and `⌘⇧A` are avoided: they mute Teams and Zoom.

## 6.3 Edge cases

| Situation                              | The user sees                              | Zmist does                                             |
|----------------------------------------|--------------------------------------------|---------------------------------------------------------|
| Internet drops mid-call                | "No internet" banner                       | Keeps 60 s of audio and resends; answers off            |
| Soniox drops                           | Nothing, or a short banner                 | Reconnects; completes the open utterance                |
| Key invalid or balance empty           | Banner with a link to fix it               | Recording continues, answers off                        |
| Model overloaded                       | "Try again" and "Answer with Sonnet"       | One automatic retry                                     |
| Other side silent for 30 s             | Hint to check sound and the app            | Checks for audio in the tapped processes                |
| No headphones                          | Advice if utterances double                | Echo cancellation on the microphone                     |
| Key pressed with no question           | Answer to the last utterance, or a prompt  | —                                                       |
| Detailed while quick is streaming      | Both in one card                           | Quick finishes; detailed appears below                  |
| Question while a file is processing    | "File still preparing" mark                | Answers from the raw text                               |
| Same file twice                        | "Already in this space"                    | Processes nothing                                       |
| File cannot be opened                  | Reason and advice on the row               | Other files continue                                    |
| Sharing the whole screen               | Reminder once: share a window              | —                                                       |
| Call longer than 5 hours               | Nothing                                    | Opens a new Soniox stream                               |
| Window closed while recording          | Red dot in the menu bar                    | Recording continues                                     |
| Mac sleeps or lid closes               | Conversation saved up to that moment       | Stops recording, closes streams                         |
| Crash                                  | "Restore conversation?" on launch          | Utterances are already in the database                  |
| Daily limit reached                    | "Double it?" banner                        | "No" → silent until tomorrow, recording continues       |
| Update available                       | Badge after the call                       | Never restarts during a recording                       |
