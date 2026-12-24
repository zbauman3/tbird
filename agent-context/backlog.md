# Backlog

Open work, open decisions, and research in progress. Items usually start in [features.md](features.md) and move here when we begin exploring them. When an item is completed or decided, remove it from here and record it in [adr.md](adr.md).

## Future work

- [x] Scaffold the app
  - [x] Xcode project with a thin app target
  - [x] Local Swift package with the four modules and their test targets
  - [x] Minimal document window with a text view
  - [x] Confirm that the app builds, launches, and passes tests
  - [x] Check the document window by eye: text shows, typing works, and files save and open
  - [x] Remove the "Hello, world!" text from new documents
- [ ] Run a local MCP server in the app, so AI tools on the Mac can work with tbird. This is for later. It should use the same `EditorCore` commands as menus, shortcuts, and voice.
- [ ] Quick Look previews and Spotlight search for `.tbird` files (ADR-0013)

### Editor build plan

Approved on 2026-12-23. It covers every Core feature in [google-docs-features.md](google-docs-features.md). Each stage ends with a working app.

1. [x] **Table prototype.** Use the system tables on TextKit 1 (ADR-0015).
2. [x] **Document model and commands.** Paragraphs, text styles, lists, and tables in `EditorCore`, with selection and undo. Typing, menus, and shortcuts all go through commands.
3. [x] **File format.** Save, open, autosave, version history, rename, move, and duplicate.
4. [x] **Text formatting.** All of it, with the toolbar and Format menu.
5. [x] **Paragraphs and lists.** Styles, alignment, spacing, indents, and every kind of list.
6. [x] **Tables.** Insert, resize, add and delete rows and columns, and cell styling.
7. [x] **Finding and moving.** Find and replace, links, and the document outline.
8. [x] **Writing tools.** Spelling, grammar, autocorrect, text shortcuts, word count, emoji, and special characters.
9. [x] **Word.** Import and export in its own module, with the screen that lists unsupported content. Markdown reuses that screen.
10. [x] **Other formats.** Markdown files, paste, and copy. Also rich text, plain text, PDF, print, and sharing.
11. [x] **Final checks.** VoiceOver, zoom, full screen, keyboard access, and menu search across the whole app. Each stage should also handle these as it goes.

**Checked by hand:** the project owner tried the editor in the running app and approved it on 2026-12-23.

Voice work has started: see [Voice system](#voice-system). Keep building every feature so voice can use it: each action is an `EditorCore` command that can be run, checked for availability, and described without the UI.

## In-progress research and ideas

### Pause and resume by voice

"Stop listening" turns the microphone off, so voice cannot turn it back on. Idea: "pause" keeps listening, but only for "resume", and ignores and shows nothing else. The project owner agrees that this matters. Still to decide:

- The phrases. They have to be heard well, and must not come up in conversation
- Whether "stop listening" itself should do this, with the button for turning the microphone off
- How it looks, so that nobody forgets that the microphone is on, and whether it turns off by itself after a while

### Voice system

Voice input has a dictation mode and a command mode (ADR-0005, ADR-0023). Command mode uses a fine-tuned Laya model (ADR-0006) to walk a decision tree (ADR-0007): select first, then act on the selection. The model only picks the action, and code decides whether it applies (ADR-0017). For example, "Select the previous sentence. Delete." becomes:

1. Selection: the sentence before the cursor
2. Delete

Findings so far are in [explorations.md](explorations.md). The work has five areas, in the order we plan to take them. Typed phrases stand in for speech until area 4, but a small speech test should happen early, because real transcripts may change how the tree should work.

#### 1. Messaging between the app and the model

A small Swift protocol: here is the phrase and the options, so which one is it, and how sure are you? It knows nothing about tbird or Laya, so it can be reused, and the command tree does not depend on where the model runs.

- [x] Define the protocol and document its contract (ADR-0018)

#### 2. Command tree

The states, the choices in each one, and how to reach every action. The tree is plain data in `VoiceCommands`, so it can be tested without a model. The editor has about 45 commands, and the prototype covered 7 actions.

The first version is built. It covers Navigate, Select, Change, and History, as described in [voice-commands.md](voice-commands.md). [tuning-voice.md](tuning-voice.md) explains how to change it. Phrases can be typed in Help > Developer Tools > Simulate Speech….

- [x] Build the first version, with a list of test phrases
- [ ] Add the Insert and Document branches
- [x] Update the Laya training data: it took "last word" as the word before the cursor, but it is the last word of the sentence
- [ ] Explore accepting a set of known formats for each command, between keywords and free language. Test the current model first, then decide:
  - A format is an action and a target, such as "[delete / remove / erase] [the] [last / next / this] [two] [words / sentences]". Each action gets a handful of verbs, and extra words such as "um" and "can you" are ignored
  - A phrase that fits a format runs right away. For any other phrase, the model only suggests the closest command, and the app asks "Did you mean…?". If nothing is close, it does nothing and says so
  - The cost: people have to learn the formats, a misheard word can break a match, and the app asks more often. In the tests of 2026-12-24, 46 of the 62 loose phrases that the model got right ran without asking
  - Base the formats on phrases from real use
- [ ] Split commands better. "Paste just the words, no styling" and "whoops, undo" are read as two commands
- [x] When should the app ask before running a command? The prototype asks below 80% confidence, and always before deleting the whole document.
- [x] How do we catch commands that are not in the tree? Phrases with words that the chosen command does not know are refused.
- [x] How do we handle free text, such as the words in a find and replace? Plain code takes it from the phrase, after words such as "find" and "replace".

#### 3. Running the model

Laya runs inside the app with Core ML (ADR-0019). [tools/voice-model](../tools/voice-model/README.md) trains, scores, and replaces models.

- [x] Can Laya run natively in Swift, and is it fast enough? Yes: 33 to 78 ms for each question on an M1 Pro
- [ ] Retrain with phrases from real use
- [ ] Where should the trained model be kept, so that a fresh clone or another Mac can get it without training?

#### 4. Speech to text

The microphone, the engine, knowing when a phrase has ended, and all of dictation mode. This is the biggest unknown, because every Laya test so far used typed text.

- [x] Which speech-to-text engine should tbird use? Apple's recognizers on the Mac, for the first version (ADR-0020)
- [ ] Try it with real voices, and tune the pause that ends a command. So far it was only tested with the system voice
- [ ] Is Apple's option for atypical speech (`atypicalSpeech`) useful? Only the dictation recognizer has it
- [x] Show words while they are being spoken: gray at the cursor when writing, and in the status bar. They are not in the document until they are final
- [x] Say punctuation and white space, such as "comma" and "new paragraph", in both modes (ADR-0021)
- [ ] A way to write the name of a mark as a word when tbird takes it for the mark, such as "that long period was hard"
- [ ] Place a mark elsewhere in one command, such as "add a comma after the last word". For now: "go to…", then "comma"
- [ ] Other spoken editing while writing, such as "scratch that"
- [ ] Keep listening when the microphone changes, for example when headphones are plugged in. Now it stops and says so
- [ ] Show progress when macOS has to download its speech files first
- [ ] Should listening follow the user to another document? Now only one document hears the microphone
- [ ] How does Laya do on real phrases and real transcribed speech from the person who will use it?

#### 5. What the user sees and controls

Switching modes, showing the current state and what was heard, and correcting mistakes. All of it has to work without the keyboard.

- [ ] How does the user switch between modes? The proof of concept uses a toolbar button.
- [ ] How does the app show the current state, what it heard, and what it is about to do? The first version has a bar below the text.
- [ ] How does the user correct a mistake?
