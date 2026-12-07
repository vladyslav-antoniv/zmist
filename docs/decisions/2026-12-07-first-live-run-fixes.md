# First live run: what broke and what changed

The first run with real keys, a real file and a real microphone (2026-12-07)
found defects no test covered. None of the changes below was compiled or run
when it was written: the first build after them is their test.

## One tap that also hears a call opened after «Start»

Before: a tap on the call apps *running when recording starts*
(`CATapDescription(stereoMixdownOfProcesses:)`). A browser's audio process
appears with its first sound, so a call opened after «Start» — the usual
order — was not in the tap and the other side stayed silent for the whole
recording.

Now: one tap on all system audio except the processes that run at the start
and are not call apps (`CATapDescription(stereoGlobalTapButExcludeProcesses:)`).

```
 at «Start»:  Music, Spotify, system sounds  ──► excluded
              Chrome helper, Zoom, …         ──► heard
 later:       any new process                ──► heard
```

The price: an app that is not a call app and starts making sound *after*
«Start» is heard too. 1.0 spec §2.1 «Capture» now describes this tap.

## Smaller fixes

- A file showed "Preparing" forever: the pipeline published every step but
  not the end of processing (`IngestionPipeline.process`).
- The microphone was asked for only in onboarding; a rebuilt app is a new app
  to macOS and recorded without it, with no prompt (`MicrophoneSource.start`).
- A second recording in one launch did not start: nothing ever cleared
  `RecordingController.active`, so «Start» opened the finished conversation.
- A Soniox stream stayed open, and billed, when its audio source failed to
  start (`RecordingSession.startChannel`).
- «Stop» waited forever when Soniox did not answer; it now gives up after
  `Budgets.sonioxFinishTimeout`.
- A failed connection to Soniox was shown as "cannot hear the microphone";
  it is now a Soniox problem (`SonioxSpeechProvider.openStream`).
- Voice processing turned the call's sound down; ducking is set to the
  minimum (`MicrophoneSource.start`).
- «Back» during a call left no way to the recording except the menu bar;
  the new-conversation screen now links to it.
- The Settings window opened 64 points tall.

## Known and not fixed

- Changing the output device mid-call (plugging in headphones) may silence
  the other side: the aggregate device is built on the output device chosen
  at the start. Put headphones on before «Start».
- Every rebuild of an ad-hoc signed app loses its permissions and its
  Keychain access. A Developer ID signature fixes both.
- `SpaceEditorView` builds a new `MaterialsModel` on every redraw.

## Later the same night: what the debug log showed

`~/Library/Logs/Zmist/zmist.log` (new: counts, formats and errors, never the
conversation) answered two questions the screen could not.

- **The user's own words never appeared.** With voice processing on, the
  microphone reports 7 channels; the converter could not mix them to one and
  returned nothing, without an error. It now takes the first channel.
- **The other side was never heard.** The tap delivered chunks for ten
  seconds and stopped at the second the microphone's voice-processing engine
  started; every chunk before that was digital silence.

```
 23:30:13  call audio: started            them: chunks arrive, -120 dBFS
 23:30:26  microphone: engine started     them: no chunk ever again
```

So voice processing is off (`Budgets.microphoneVoiceProcessing`), the
microphone starts before the tap, and the tap checks the system-audio
permission before it is built: a tap without it is silent and reports
nothing, and a rebuilt ad-hoc signed app loses the permission while System
Settings still shows the switch on. 1.0 spec §2.1 «Capture» now says voice
processing is off.

## Loudspeakers: the microphone is muted while the other side sounds

With voice processing off, the other side's voice from the loudspeakers was
written down as the user's. Until echo cancellation works next to the tap,
`RecordingSession` does the simple thing: when the Mac plays through its own
speakers or a display (`AudioOutput.isLoudspeaker`), microphone audio is
replaced with silence while the tap is voiced and for
`Budgets.loudspeakerEchoTail` after. With headphones nothing is muted.

The price: on loudspeakers, words the user says *over* the other side are
lost. Headphones remain the way to talk over someone.

## The chat could not be scrolled during a call

Every new live word scrolled the chat to its end, several times a second, so
reading back was impossible. The chat now follows the newest line only until
the user scrolls up; an arrow brings it back. "Scrolled up" is read from the
top of the chat's content: new lines make the content longer but do not move
its top, a scroll does.

## Answers in two parts: the materials, then the user's own words

The owner asked for it after the first real call. Every quick and detailed
answer now ends with a second part: one or two sentences, first person,
plain spoken words, the way the user would say it out loud to a teacher or a
colleague — polite, never the slang or swearing of a chat with a friend. The first part stays close
to the materials and keeps its sources.

```
 Quick · Haiku 5.5 · 1.4 s
 What the materials say, one or two sentences.        ← sources below
 ┃ In your own words
 ┃ The same thing, as the user would say it.
 [ Lab_1.pdf, p. 3 ]
```

- The model writes the second part after a line starting with `SAY:`
  (`SpokenPart`); the text is stored whole and split when shown.
- Only the quick *task* and the detailed instruction changed. The shared
  Haiku prefix is byte for byte what it was, so the cache guardrail holds.
- `quickAnswerMaxTokens` 120 → 220, `detailedAnswerMaxTokens` 600 → 800
  (raised again below).
- The floating panel shows the second part when there is one.
- Copy and JSON export carry the text with its `SAY:` line, unformatted.

## Hotkeys: one modifier, neighbouring letters

`⌘⇧J` for the answer used most was two modifiers too many for a live call.

| Action            | Right hand | Left hand |
|-------------------|------------|-----------|
| Quick answer      | `⌘M`       | `⌥S`      |
| Detailed answer   | `⌘J`       | `⌥F`      |
| Full screenshot   | `⌘K`       | `⌥D`      |
| Region screenshot | `⇧⌘K`      | `⇧⌥D`     |
| Floating panel    | —          | `⌃⌥F`     |
| Summary           | —          | `⌃⌥E`     |

"Screenshot, then detailed" is `⌘K ⌘J` or `⌥D ⌥F`: two neighbouring keys.
The left hand has ⌥ because ⌘S, ⌘D, ⌘F and ⌘X belong to every app. While
Zmist runs, these keys do not reach other apps: ⌘J (downloads in a browser),
⌘K (links, Slack's switcher, VS Code's chords), ⌘M (minimize). The Settings
choice of one hand halves that, and since the review below the answer and
screenshot keys are taken only while Zmist records. The «⌘K» label on the
spaces screen, which never switched spaces, is gone; 1.0 spec §6.2 «Hotkeys»
lists the new keys.

## What a hotkey answers

A hotkey answered the other side's last line whatever it was, so after «Так,
так» the quick answer explained that this was not a question.
`ConversationWindow.lastQuestion` now skips a reaction shorter than
`Budgets.questionMinimumWords` and takes the last line of real length by
either side within `Budgets.questionLookBack`; with nobody on the other side
yet it takes the user's own last line. The prompts tell the model to answer
and never to describe the conversation.

## A microphone plugged in mid-call silenced the user

`AVAudioEngine` stops when the input device changes and does not start
again. `MicrophoneSource` now listens for
`AVAudioEngineConfigurationChange` and starts again on the new device, in
its format. Not followed yet: the output side. The tap stays on the output
device chosen at the start, and "loudspeakers or headphones" is decided once
per recording.

## Answers were cut in the middle of a word

At 220 tokens the second part of a quick answer ended mid-word: the first
part ran long, and Ukrainian takes several tokens a word. The ceiling is 400
(detailed: 1,000) and the prompt now gives word limits: 30 for the first
part, 25 for the second. The quick task also stopped naming one line as "the
question": it asks for the latest question or request in the conversation,
whoever said it, and gives the line the key was pressed after only as a hint.

## What a request sees when a key is pressed

Checked against Anthropic's documentation on 2026-12-07: on Sonnet 5.5
`thinking: {"type": "between_tools"}` is the way to turn up-front thinking
off and is accepted at effort `low`; the detailed request is built that way.

Three changes to what the models are given:

- **Words still being said.** Soniox makes a line final a second or two
  after the speaker stops; until then it was not in the request, so a key
  pressed right after a question answered the line before it. The live lines
  now join the conversation the request carries (they are not stored twice).
- **What the files are searched for.** Not one line («Угу») but the last
  `Budgets.retrievalLines` lines by either side within
  `Budgets.questionLookBack`; page selection is asked for the latest question
  in those lines.
- **The shared Haiku prefix is untouched** by all of tonight's prompt work:
  everything new is in the task, the last block of the request.

## After the review: what changed

A review of the night's changes, with the compiler and the test suite,
found these and they are fixed. Not every fix had a test that goes red
without it: the Opus ceiling, the keys taken only while recording, the
replaced key handlers and the final "Preparing" update had none. The second
review below added tests for the ones that can be tested in the package.

- **How an answer ends.** Only `tool_use` was read before; everything else
  was saved as a finished answer. Now `max_tokens` keeps the text and marks
  the card "The answer was cut short." with «Try again»; `refusal` is a
  failed card; `pause_turn`, a tool asked for after the last round, or no
  answer text is a failed card and nothing is saved. The tokens billed are
  logged in every case, page selection included, before the card shows the
  failure.
- **Opus gets room to think.** Opus 5.5 cannot turn thinking off, and
  thinking counts against `max_tokens`. The detailed ceiling depends on the
  model: Opus 3,000, Sonnet 1,000 (`Budgets.detailedAnswerMaxTokens(for:)`).
  The price estimate on the materials screen uses the same number.
- **Page images are read only for the chosen pages.** Before, one missing
  image file anywhere in a space failed every detailed answer, and a quick
  answer too. Now a chosen page whose image is gone goes as text, and the
  debug log gets its tag, nothing else. Until it is read, a visual page
  is weighed as its largest render.
- **Live lines are merged, not appended.** A line that became final between
  the key press and the read was sent twice, and live lines came after
  later stored ones. Now a live line is dropped once its speaker has a
  stored line that starts no earlier, and everything is in time order.
- **Soniox after «Stop».** The finish timeout could close a session while it
  was reconnecting; the reconnect then opened a new billed stream after
  «Stop». Now every step of a reconnect checks the session is still
  recovering, a connection that arrives after the close is shut at once and
  its seconds are billed, and the timeout runs on the session's clock.
- **Keys belong to other apps between calls.** `⌘M`, `⌘J`, `⌘K` and the left
  hand's keys are registered only while Zmist records. Each Settings change
  also used to add one more handler to every key, so one press sent two
  answer requests; the handlers are replaced now.
- **Smaller ones.** The microphone's device-change observer is read and
  written under its lock. A stopped or failed card and the floating panel
  no longer show `⟦f1:12⟧` tags; the panel's question is the one the
  answer was given to. `SAY:` counts only at the start of a line, bold or
  not. The converter logs an empty output only after ten in a row.

## Second review: what changed

A second review walked whole paths instead of the diff. Each fix below that
can run in the package has a test, and each such test was checked by
breaking the fixed line on a copy: it goes red.

- **Sheets that could not be closed.** The source preview and "How the
  answer was built" had no button; on macOS such a sheet ignores Esc. Both
  have Close, which Esc presses.
- **«Stop» during «Start».** Stop ran inside a start that was still opening
  streams; what the start opened afterwards stayed open and billed. «Stop»
  now waits for the start, and a channel that opens after a stop is closed
  at once.
- **«Stop» held by a reconnect.** When sending the end frame found the
  connection gone, the reconnect ran inside `finish()` before its timeout
  existed. The timeout starts first now, and the end frame is sent on its
  own task.
- **Which line a key answers.** An old line of the other side won over
  everything said since. Only the last `questionLookBack` counts now
  (1.0 spec §4.1 «Quick answer»).
- **Screenshots.** The image is taken only when its answer's request goes;
  "an earlier screenshot" is said only after an answer with it came back;
  «Try again» sends it again. The display is matched by id, and a region is
  measured from its own screen, so a second display works. The region overlay
  is a panel that takes the keys: Esc closes it and stops no answer.
- **A stopped answer.** Stopping during page selection showed an error and
  lost the selection's cost. The selection now finishes, is logged, and the
  card says "stopped". The cost of any stopped answer is written on its own
  task: the database refuses a write from a cancelled one.
- **Billing.** A page selection paid before a later step failed, and an
  answer that could not be saved, are logged too.
- **The rolling summary.** Answers read the conversation once at «Start», so
  they never saw the summary. They read it before every request now; it goes
  in the messages, after the cache breakpoints.
- **The microphone after a device change.** A new engine on every restart,
  one more try after a second, then a banner. An Objective-C exception from
  `installTap` is caught (`CObjCException`, a small target in the package)
  instead of ending the app.
- **Two quick presses** sent two paid requests; the second now cancels the
  first before it sends anything.
- **«Try again» on a cut answer** is not "Wider" any more.
- **A live line merged into the line before it** was sent twice; it is
  dropped now.
- **The debug log** keeps its newest megabyte when it passes 5 MB at launch.
- **«No internet» cards** have «Try again».
- **Key codes** live in `HotkeyKeyCodes` in the package, with a test that
  every key of `HotkeyTable` has one.

Checked only by hand, because the package cannot run them: the Close buttons,
the region overlay over a full-screen app, a second display, and a real
microphone change.

## Everything the keys do, also by mouse

Some actions could be reached only by a key or from the menu bar. The keys
stay as they are; the window now has a button for each:

- a gear in the title bar of every screen opens Settings;
- while recording, a row of icons above the input field: quick answer,
  detailed answer, screenshot, region, floating panel — each does exactly
  what its key does, and its tooltip shows the keys for the hand setting;
- a «…» menu in the conversation: stop answers (`Esc`), detailed answer to
  the typed text (`⌘Enter`), and «Export JSON» after the call;
- the after-call card's «JSON» is «Export JSON»; «Write summary» shows its
  key in a tooltip instead of in its label, since the right-hand setting has
  no summary key.

1.0 spec §6.2 «Hotkeys» lists where each action's button is. The menu bar's
«Show Zmist», «Check for updates» (not built) and «Quit» need no button in
the window.

## Known limits

- **Speakers that are not built in.** Bluetooth, USB and AirPlay speakers
  are taken for headphones: the microphone is not muted, and the other
  side's voice from them is written down as the user's.
- **On loudspeakers any new sound mutes the microphone.** The tap hears
  every process that starts after «Start», so a video or a notification
  sound mutes the user too, not only the other side's voice.
- **A short line of the user's can become the question.** When only the
  user has spoken, their last line is answered; if nothing longer was said
  in the minute before, a «Угу» is sent as the question and billed.
- **A cut answer is marked on its card only.** History shows the saved text
  without the "cut short" note.
- **A headset as the output device.** The tap's aggregate device is built on
  the output device; for a headset with a microphone (AirPods, a USB
  headset) the "them" channel may stay silent. Not seen on a real device yet;
  rehearse with the device of the call.
- **A space near the 70,000-token "reads in full" budget.** Page selection
  adds the transcript and the search snippets and can pass 100,000 tokens;
  the detailed answer then fails and its card speaks of the quick answer.
- **Words said while a new Soniox stream connects** after a refused
  reconnect are not sent, and no "audio lost" is shown.
- **A reconnect holds the call-audio task.** While a send waits for the
  recovery, the source keeps about 5 s of audio; a longer outage drops the
  rest without "audio lost".
- **No Claude credits** may come back as HTTP 400, not 402, and show as
  "Claude refused the request" instead of the top-up card.
- **An open Settings window** saves its own copy of the settings and can
  undo a daily limit raised from the banner meanwhile.
- **Sleep with the window closed** does not stop the recording, and quitting
  during a recording leaves the conversation unended until the next launch.
- **A file that failed** cannot be added again until it is deleted.
- **A tap that stops in the middle of a call** shows no banner; the
  watchdog checks only the first sound.
- **Strings without Ukrainian translation**: "In your own words", "To the
  latest line", "Return to the recording" and three permission hints.

## The floating panel becomes a prompter

Over a full-screen presentation the panel is read, not glanced at, so it now
holds only what the user needs to speak: the question in one grey line and,
under it, the words to say — the `SAY:` part, or the main part until that is
written — in full, one step larger than body text, without page tags,
updated while the answer streams. The «● Recording» line is gone; "Not
recording" stays. The panel starts 420 points wide, grows with the text to
40% of the screen and then scrolls, moves by a drag anywhere, and keeps its
size and place between launches (`setFrameAutosaveName`); a place on a
display no longer connected opens in the top-right corner. It sits at
`.statusBar` level on every Space and never becomes the key window, so the
presentation keeps the keyboard. It grows but never shrinks by itself:
shrinking to each new answer would undo a size the user chose. One panel
lives for the whole launch and the toggle reads whether it is visible, so
closing it with its own × no longer costs a second press. 1.0 spec §6.4
«Floating panel» describes it; the mockup `10-floating-panel.png` still shows
the old three lines. No test covers the window itself; to check by hand:
the drag, the resize, the saved place, and the panel over a full-screen app.
