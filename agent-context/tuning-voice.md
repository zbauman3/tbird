# Tuning voice

How to change what voice understands, for whoever comes back to this later. The command tree is meant to be revised as we learn what people really say. [voice-commands.md](voice-commands.md) says what the commands are.

## The path of a phrase

| Step | Where |
|---|---|
| 1. A transcriber delivers a finished phrase | `SpeechInput`: `Transcriber`. The microphone uses `AppleTranscriber` in `AppleSpeech`, and typed phrases use `TypedTranscriber` |
| 2. Fixed phrases, such as "pause listening", are matched by plain code | `VoiceControl.swift` |
| 3. In dictation mode, marks such as "comma" are found, and the phrase is written. In command mode, it is read: first as marks, and then as commands | `SpokenText`: `MarkList`. `DictationWriter.swift` writes |
| 4. The reader splits it into commands and walks the tree, asking one question per level | `CommandReader.swift` |
| 5. A model answers each question with one choice, or none, and how sure it is | `Decisions`: `DecisionModel`. `LayaModel` if there is a trained one, or `KeywordModel` |
| 6. The chosen action returns steps, without looking at the document | `Commands/*.swift` |
| 7. Each step runs if it applies. If not, the user is told why | `VoiceSession.swift`, `Refusals.swift` |

Files without a module are in `TbirdKit/Sources/VoiceCommands/`.

## Speech to text

- **How long a pause ends a command:** `commandPause` in `AppleTranscriber.Settings`. Shorter is quicker, but cuts off people who stop to think.
- **What counts as a pause between two dictated phrases:** `textGap`. It decides how much "scratch that" takes back.
- **Phrases that switch modes:** `ModePhrases.swift`. Phrases that undo while dictating: `VoiceControl.swift`. They must be phrases that nobody writes by themselves, and recognizers must hear them right: test new ones with several voices. They also end sooner (`quickPause`).
- **How a phrase joins the text before it:** `place` in `DictationWriter.swift`, and `written` in `SpokenText.swift`.
- **Words that are often misheard:** add them to `VoiceHints.swift`. Each entry makes listening start about 8 ms later. If a whole command still arrives as something else, such as "a line right", add it to `misheardCommands` there.
- **Which wording to suggest:** the one that recognizers hear best. "Scratch that" is better than "undo", and "remove bold" and "remove italics" are better than "unbold" and "unitalicize". Messages and help should use those.
- **Another engine:** write a type that follows `Transcriber`, and use it in `App/Sources/Document.swift`.

## Fixing a phrase that went wrong

1. **Reproduce it.** Open Help > Developer Tools > Simulate Speech…, type the phrase, and read the gray line below it. It shows the path through the tree and the confidence. Copy Log copies all commands as test lines. For what went wrong on another Mac, ask for a file from Help > Export Debug Log…, and look at `problems`. It can hold private words, so keep it out of git.
2. **Write the test first.** Add the phrase to `TbirdKit/Tests/VoiceCommandsTests/Phrases/commands.txt` with what it *should* have meant. The format is explained at the top of that file. Never paste a log without reading it: it holds what happened, not what was right.
3. **Find the cause and fix it there:**

| What you see | Where to fix it |
|---|---|
| `none`, for a command that exists | Add the wording to the node's phrases in `Commands/` |
| The wrong command | Keywords: make the wording more specific. The earliest match wins, then the longest. Laya: add similar phrases to the training |
| Words from the document are taken for a command, as in "select gold statue" | `firstWords` in `CommandNode.swift`, if the first word can only mean one branch. Then no model is asked |
| The right command, but the wrong text ("word last") | `Target.swift`. It is shared, so this affects every command |
| A number is missing, or counts the wrong thing | `PhraseNumbers.swift`. Number words, such as "couple", are in `VoiceTuning.swift`, or in `Words.swift` if they mean the same everywhere |
| `refused`, because of a harmless word | Add the word to `fillers` in `VoiceTuning.swift`. If people pause after it, as after "whoops", also add it to `interjections` in `CommandReader.swift` |
| It asks too often, or not often enough | `askBelow` in `VoiceTuning.swift` |
| Something happens for a phrase that is no command, or asks for what does not exist | `Commands/Missing.swift`. It refuses "don’t delete that" and "how do I delete a row", for every model |
| Understood, but the message does not help | `Refusals.swift` |
| Two commands were read as one, or one as two | `CommandTree.split` in `CommandReader.swift` |

4. **Run the tests:** `swift test --package-path TbirdKit --filter VoiceCommandsTests`. All other phrases have to keep their meaning. If one changes, decide whether that is right before you change its line.

Prefer a general rule or a plain wording over a special case for one phrase. When unsure, let a phrase be refused: doing nothing is better than doing the wrong thing.

## Punctuation and white space

- **Add a mark or a wording:** an entry in `MarkList.standard`, in `Mark.swift`. It says what is written and how it sits beside words. Both modes follow at once.
- **A name is taken for a mark, but was meant as a word:** `articles` and `isOrdinary` in `SpokenText.swift`. Keep the rules few and easy to explain. Do not add words that can end a sentence, such as "that".
- **What recognizers return** is in the tests in `SpokenTextTests`. Add real examples there first.

## Wordings

- "…" stands for any words in between: "make … bold" matches "make the last word bold".
- Case, punctuation, and number words do not matter. "Three" and "3" are the same, and so are "twenty first" and "21st".
- A test checks that every wording in the tree reaches its own node, so clashes show up at once.

## Adding a command

1. The action must exist in `EditorCore` as an `EditorCommand` first, because all input methods share the same commands.
2. Add an `.action` or `.change` node to the right file in `Commands/`, with an id, a title, a meaning, and wordings. The title is shown to the user. The meaning is for a language model.
3. Set `usesTarget` if the phrase can name the text it is about.
4. If it can fail to apply, `canPerform` in `EditorSession` has to say so, and `Refusals.swift` needs a message.
5. Add phrases to `commands.txt`, and update [voice-commands.md](voice-commands.md), and the article for users, `TbirdKit/Sources/HelpCenter/Articles/voice-commands.md`. A test checks that every phrase in its table works.

**Taking a command away:** remove its node, and add the ways to ask for it to `Commands/Missing.swift`, with what to say instead. Without that, a trained model picks whatever is closest: "loose letter spacing" changed the space between lines. Set its test phrases to `refused missing.<id>`. For the next model, take its line out of `paraphrases.txt` and move the wordings to `other.txt`.

**Before there is a new model:** set `isUntrained` on the node. Its listed wordings work right away, and the model is not offered the choice. No command needs that right now. In a test, one new choice made the model take "stick what I copied in here" for cutting. Add the command to the item about retraining in [backlog.md](backlog.md).

A new top-level branch gets its own file and is added in `StandardTree.swift`. Agree on it with the project owner first.

Treat ids as permanent. Test lines and a model's training data refer to them.

## Changing the model

[tools/voice-model](../tools/voice-model/README.md) makes and scores models, and explains how to retrain or replace one.

- **After changing the tree:** the keyword model follows at once. A trained model knows only the tree it was trained on, so retrain it, and compare the scores.
- **To compare models in the app:** Help > Developer Tools > Voice Model.
- **`knowsOnlyListedWords`** in `VoiceTuning.swift` is on for the keyword model. It refuses phrases with unknown words. A language model gets the whole phrase and decides by itself.
- **`takesListedWordingsDirectly`** lets phrases that use only listed wordings skip the language model. Those have one clear meaning, and the keyword model finds it at once. So a new wording in the tree works right away, even before retraining. `plainWords` lists the few other words that such a phrase may have.
- **`askBelow`** comes from the model, because models differ in how sure they are.

## Reviewing after some time

1. Collect logs from real use, with the user's permission. They contain what the user said and wrote, so do not commit them as they are.
2. Look for `none`, `refused`, questions that were answered with "no", and commands followed by "undo". These are the mistakes.
3. Turn the useful ones into test lines, with private words replaced, and fix them as above.
4. Record larger changes in [adr.md](adr.md).
