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
| 6  | During a call             | Live chat, cost meter, input field, a row of call buttons, «…» menu     |
| 7  | Answers                   | Quick and detailed cards with source chips                              |
| 8  | Screenshot                | Thumbnail attached to the next answer                                   |
| 9  | File mid-call             | Drop zone, file card with state                                         |
| 10 | Floating panel            | A prompter over a full-screen presentation: the question and the words to say (§6.4) |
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
| 24 | Source preview            | The original page with the quote highlighted; Close or Esc              |
| 25 | How the answer was built  | Each step with time, tokens and price, from `usage_log`; Close or Esc   |

## 6.2 Hotkeys

| Action            | Right hand | Left hand |
|-------------------|------------|-----------|
| Quick answer      | `⌘M`       | `⌥S`      |
| Detailed answer   | `⌘J`       | `⌥F`      |
| Full screenshot   | `⌘K`       | `⌥D`      |
| Region screenshot | `⇧⌘K`      | `⇧⌥D`     |
| Floating panel    | —          | `⌃⌥F`     |
| Summary           | —          | `⌃⌥E`     |

One modifier and neighbouring letters: "screenshot, then detailed" is `⌘K ⌘J`
or `⌥D ⌥F`. The left hand has `⌥` because `⌘S`, `⌘D`, `⌘F` and `⌘X` belong to
every app. Answer and screenshot keys are taken from other apps only while
Zmist records (`⌘M` minimize, `⌘J` downloads, `⌘K` links are theirs the rest
of the time); the floating panel and summary keys are always on.

In the window: `⌘R` record, `⌘N` new conversation, `⌘L`
input field, `Enter` / `⌘Enter` typed question, `⌘V` paste, `Esc` stop the
answer, `⌘O` add files, `⌘F` search, `⌘E` export, `⌘,` settings.

**Every key is also a button.** Keys only speed things up; the mouse reaches
everything in the window:

| Action                                | Button in the window                                          |
|---------------------------------------|---------------------------------------------------------------|
| Quick answer, detailed answer         | Row of icons above the input field, while recording           |
| Full screenshot, region screenshot    | The same row                                                  |
| Floating panel                        | The same row (also in the menu bar)                           |
| Summary                               | «Write summary» on the after-call card                        |
| Export JSON                           | «Export JSON» on the after-call card; «…» menu after the call |
| Stop answers (`Esc`)                  | «…» menu of the conversation                                  |
| Detailed answer to typed text (`⌘Enter`) | «…» menu of the conversation                               |
| Stop recording                        | «Stop» in the title bar while recording                       |
| Settings                              | Gear in the title bar of every screen                         |

Each button's tooltip names the action and its keys for the hands setting
chosen; with no key for that setting, only the action.

A setting picks "both hands", "right" or "left"; a change applies at once,
without a relaunch. Every key can be changed; conflicts are checked. `⌘⇧M` and `⌘⇧A` are avoided: they mute Teams and Zoom.

## 6.3 Edge cases

| Situation                              | The user sees                              | Zmist does                                             |
|----------------------------------------|--------------------------------------------|---------------------------------------------------------|
| Internet drops mid-call                | "No internet" banner; «Try again» on the card | Keeps 60 s of audio and resends; answers off         |
| Soniox drops                           | Nothing, or a short banner                 | Reconnects; completes the open utterance                |
| Key invalid or balance empty           | Banner with a link to fix it               | Recording continues, answers off                        |
| Model overloaded                       | "Try again" and "Answer with Sonnet"       | One automatic retry                                     |
| Other side silent for 30 s             | Hint to check sound and the app            | Checks for audio in the tapped processes                |
| No headphones                          | Advice if utterances double                | Mutes the microphone while the other side sounds (§2.1) |
| Key pressed with no question           | Answer to the last line of real length, or a prompt | Rules of §4.1                                  |
| Detailed while quick is streaming      | Both in one card                           | Quick finishes; detailed appears below                  |
| Question while a file is processing    | "File still preparing" mark                | Answers from the raw text                               |
| Same file twice                        | "Already in this space"                    | Processes nothing                                       |
| File cannot be opened                  | Reason and advice on the row               | Other files continue                                    |
| Sharing the whole screen               | Reminder once: share a window              | —                                                       |
| Call longer than 5 hours               | Nothing                                    | Opens a new Soniox stream                               |
| Window closed while recording          | Red dot in the menu bar                    | Recording continues                                     |
| Mac sleeps or lid closes               | Conversation saved up to that moment       | Stops recording, closes streams                         |
| Microphone gone after a device change  | "The microphone stopped. Press Stop and start again." | One more try after 1 s (§2.1)                |
| «Stop» while «Start» still runs        | Recording until the start ends             | Then stops; nothing stays open (§2.3)                   |
| Crash                                  | "Restore conversation?" on launch          | Utterances are already in the database                  |
| Daily limit reached                    | "Double it?" banner                        | "No" → silent until tomorrow, recording continues       |
| Update available                       | Badge after the call                       | Never restarts during a recording                       |

## 6.4 Floating panel

A prompter over a full-screen presentation: the user reads the words to say
without leaving the slides.

```
 ┌ Zmist ──────────────────────────── × ┐
 │ Яке живлення у цієї схеми?           │  ← the question, one grey line
 │ Схема живиться від дванадцяти        │  ← the words to say, one step
 │ вольт від мережі.                    │    larger than body text
 └──────────────────────────────────────┘
```

- **What it shows.** The question the latest answer was given to (before
  any answer, the line a hotkey would answer now), in one line. Under it the
  words to say: the latest answer's `SAY:` part, or its main part until that
  part is written (§4.1 «Quick answer», §4.3 «Detailed answer»), without page
  tags, with no line limit, updated while the answer streams. When nothing
  is recorded it says "Not recording"; there is no "Recording" line.
- **Size.** 420 points wide at first. The height grows with the text up to
  40% of the screen's height; longer text scrolls. It never shrinks by
  itself: a size the user chose stays until longer text needs more room.
- **Place.** It moves by a drag anywhere on it and can be resized. Size and
  place are kept between launches; a saved place on no connected screen
  opens in the top-right corner.
- **Always on top, never in the way.** It stays above full-screen apps on
  every Space (`.statusBar` level), does not move with Spaces, never takes
  the keyboard focus and does not hide when Zmist is not the active app.
- **Open and close.** Its key (§6.2), the call buttons or the menu bar show
  and hide it. Closed by its own ×, it shows again on the next press.
