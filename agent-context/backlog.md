# Backlog

Open work, open decisions, and research in progress. Items usually start in [features.md](features.md) and move here when we begin exploring them. When an item is completed or decided, remove it from here and record it in [adr.md](adr.md).

## Future work

- [ ] AI apps (ADR-0029):
  - Try it with Claude Desktop and Claude Code in daily use, and tune the descriptions of the tools
  - More tools: add and remove table rows and columns, set their sizes, undo, open a recent document, and export
- [ ] Quick Look previews and Spotlight search for `.tbird` files (ADR-0013)
- [ ] Work on the UI. What to change is still to be decided

The editor itself is finished: every Core feature in [google-docs-features.md](google-docs-features.md) works. Keep building every feature so voice can use it: each action is an `EditorCore` command that can be run, checked for availability, and described without the UI.

## In-progress research and ideas

### Voice system

Voice input has a dictation mode and a command mode (ADR-0005, ADR-0023). Command mode uses a fine-tuned Laya model (ADR-0006) to walk a decision tree (ADR-0007): select first, then act on the selection. The model only picks the action, and code decides whether it applies (ADR-0017). For example, "Select the previous sentence. Delete." becomes:

1. Selection: the sentence before the cursor
2. Delete

Findings so far are in [explorations.md](explorations.md). The work has five areas, in the order we plan to take them. Typed phrases stand in for speech until area 4, but a small speech test should happen early, because real transcripts may change how the tree should work.

#### 1. Messaging between the app and the model

A small Swift protocol: here is the phrase and the options, so which one is it, and how sure are you? It knows nothing about tbird or Laya, so it can be reused, and the command tree does not depend on where the model runs.

#### 2. Command tree

The states, the choices in each one, and how to reach every action. The tree is plain data in `VoiceCommands`, so it can be tested without a model. The editor has about 45 commands, and the prototype covered 7 actions.

The first version is built. It covers Navigate, Select, Change, and History, as described in [voice-commands.md](voice-commands.md). [tuning-voice.md](tuning-voice.md) explains how to change it. Phrases can be typed in Help > Developer Tools > Simulate Speech….

- [ ] Add the Insert and Document branches
- [ ] Explore accepting a set of known formats for each command, between keywords and free language. Test the current model first, then decide:
  - A format is an action and a target, such as "[delete / remove / erase] [the] [last / next / this] [two] [words / sentences]". Each action gets a handful of verbs, and extra words such as "um" and "can you" are ignored
  - A phrase that fits a format runs right away. For any other phrase, the model only suggests the closest command, and the app asks "Did you mean…?". If nothing is close, it does nothing and says so
  - The cost: people have to learn the formats, a misheard word can break a match, and the app asks more often. In the tests of 2026-12-24, 46 of the 62 loose phrases that the model got right ran without asking
  - Base the formats on phrases from real use
- [ ] Split commands better. "Paste just the words, no styling" is read as two commands. "I'm not happy with this paragraph, remove it" deletes twice, but asks first

#### 3. Running the model

Laya runs inside the app with Core ML (ADR-0019). [tools/voice-model](../tools/voice-model/README.md) trains, scores, and replaces models.

- [ ] Retrain with phrases from real use. More training on made-up phrases is not worth much now (see "Better descriptions, and model 4" in [explorations.md](explorations.md))
  - Copy without styles (`change.clipboard.copy-plain`, ADR-0043). It works in its listed wordings, such as "copy without styles", but the model is not offered it, so looser ones, such as "copy just the words", do something else. With a new model, remove `isUntrained` from the node
  - Change the `meaning` of Clear Styles in `Change.swift` from "formatting" to "styles" with the new model
  - Teach it that a description is not a command. Model 4.1 takes "select gold statue" for a style (italic, 42%), and "select small table" for deleting the table (89%), although nobody says "gold statue" for "make the statue gold". Train with searched text that has colors, sizes, and names of things in the editor in it, after every wording that takes searched text ("select", "find", "go to", "pick", "grab"), and with bare descriptions, such as "gold statue", that mean nothing. After "select", plain code already gets these right (`firstWords` in `CommandNode.swift`), so test the model without that

#### 4. Speech to text

The microphone, the engine, knowing when a phrase has ended, and all of dictation mode. This is the biggest unknown, because every Laya test so far used typed text.

- [ ] Try it with real voices, and tune the pause that ends a command. So far it was only tested with the system voice
- [ ] Is Apple's option for atypical speech (`atypicalSpeech`) useful? Only the dictation recognizer has it
- [ ] A way to write the name of a mark as a word when tbird takes it for the mark, such as "that long period was hard"
- [ ] Place a mark elsewhere in one command, such as "add a comma after the last word". For now: "go to…", then "comma"
- [ ] Delete a mark by its name. "Delete the period" deletes the character before the cursor, whatever it is. It should find the nearest one before the cursor, or refuse
- [ ] Keep listening when the microphone changes, for example when headphones are plugged in. Now it stops and says so
- [ ] Show progress when macOS has to download its speech files first
- [ ] Should listening follow the user to another document? Now only one document hears the microphone
- [ ] How does Laya do on real phrases and real transcribed speech from the person who will use it?

#### 5. What the user sees and controls

Switching modes, showing the current state and what was heard, and correcting mistakes. All of it has to work without the keyboard.

- [ ] Are the ways to switch modes good enough? There are phrases, a toolbar switch, and a menu.
- [ ] How does the app show the current state, what it heard, and what it is about to do? The first version has a bar below the text.
- [ ] How does the user correct a mistake?
