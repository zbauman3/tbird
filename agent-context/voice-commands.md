# Voice command tree

**Status:** first version, built. To change it, see [tuning-voice.md](tuning-voice.md). This describes what can be said in command mode and which editor commands it leads to. Insert (tables, links) and Document (save, zoom, print) are left out for now.

## How a phrase is handled

1. Plain code checks for the [always available](#always-available) phrases. These never reach the model.
2. The model answers one question at a time, starting with the branch. It always sees the same choices, whatever the state of the document.
3. Plain code reads numbers, such as "3 words", and quoted or searched text, such as the word in "go to banana".
4. The user is asked "yes or no?" if the model is unsure, and always before deleting the whole document. An unsure guess that cannot work counts as not understood.
5. The app asks the editor whether the command applies (`canPerform`). If it does, it runs. If not, nothing changes and the user is told why, and what to say instead. That goes for the whole phrase: if its second command does not apply, the first one is taken back (ADR-0038).

Phrases that only ask for [punctuation or white space](#punctuation-and-white-space) are also found by plain code, before the model.

## Punctuation and white space

These work in both modes, from one list. In dictation mode they can be anywhere in what is said. In command mode the whole phrase has to be marks: "comma", "period, new line", "add a question mark".

| Kind | Marks |
|---|---|
| Punctuation | period (full stop), comma, question mark, exclamation point (exclamation mark), colon, semicolon, ellipsis (dot dot dot) |
| Between words | dash, hyphen, slash, backslash, underscore, at sign, apostrophe, ampersand, plus sign, equals sign |
| Around words | open quote, close quote (unquote), quotation mark, quote … unquote, open and close parenthesis or bracket, hashtag, asterisk, percent, degree, dollar, euro, pound sterling, yen, and cent sign |
| White space | space bar, tab key, new line (one Return), new paragraph (two Returns). "Space" and "tab" work when nothing but marks is said |

- **A name is an ordinary word** right after "a", "an", "the", "my", "your", "our", "their", or "every", and right before "of": "the comma is missing", "a long period of time". This is for writing. In command mode, "add a comma" is clear.
- **Only punctuation that is said gets written.** A pause means nothing, however long it is (ADR-0049).
- **Selected text stays in command mode.** The mark goes after it. In dictation mode it is replaced, as when typing.
- **Sentences and paragraphs start with a capital letter.** In the middle of a sentence, words such as "And" lose the one that the recognizer gives them after "scratch that" or a change of mode.
- **"Cap" and "all caps"** before a word work while writing. Apple's recognizer does that by itself.
- **Undo** takes back a whole phrase.

## While dictating

These work without leaving dictation mode. They count only by themselves, with a short pause before and after. "Command mode" needs no pause after it, only the usual short stop before it, so "We went to the lake. Command mode. Bold. Dictation mode. And then…" works at the speed of ordinary speech. "I like command mode" and "the command mode" are text.

| Say | What happens |
|---|---|
| "scratch that", "undo", "undo that" | Undoes the last step, usually the last phrase. Say it again to go further back. "Undo, undo" is two steps |
| "redo that", "redo" | Brings it back |
| "next line", by itself | A line break. As a command, it moves the cursor |
| "command mode" | [Command mode](#switching-modes) |
| "pause listening" | [Pauses](#pausing) |

## Switching modes

The names are "dictation mode" and "command mode". Only these are suggested, but many others work, too:

- **With an opening:** "switch to", "go to", "back to", "start", "enter", and so on
- **Other names:** "writing", "write", "text", "typing", or "speech" for dictation, and "edit" or "editing" for commands
- **Without "mode":** "start dictating", "switch to writing", "start commands". In command mode, "dictate" and "dictation" are enough
- **Misheard, only in command mode:** "right mode", "ride mode", "riding mode"
- **After a change, dictation goes on after the selected text:** "select last word", "bold", "dictation mode". The new words look as that text did before, so only the selected word is bold. A font or size for whole paragraphs stays, and so does what was taken away, such as with "unbold". Text that was only selected is replaced, as when typing
- **After a command, without a pause:** "italic, dictation mode". Dictation starts even if the command did not apply, because text would follow. "Find dictation mode" and "select the word dictation" look for the words

In command mode, other short phrases that end in "mode", and "right" or "write" by themselves, do nothing and get **feedback**. They never reach the model, because it takes them for "align right".

## Pausing

"Pause listening" or "stop listening" pauses voice, in both modes. From then on, only "resume listening", "start listening", and "unpause" do anything, and only by themselves. Everything else is dropped: it is not shown, written, or logged. After that, voice goes on in the same mode.

The microphone stays on while paused, for as long as it takes. No phrase turns it off, because then no phrase could turn it back on. The microphone button and the Voice menu do that. The pause button beside the microphone pauses and goes on, too (ADR-0044).

## Top level

| Branch | Meaning |
|---|---|
| Navigate | Move the cursor |
| Select | Choose text |
| Change | Act on the selection, or at the cursor |
| History | Undo and redo |
| None of these | Not a command we know. Nothing happens, and the user is told it was not understood |

## Target (shared)

Navigate, Select, and Change all use this to say which text is meant.

| Question | Choices |
|---|---|
| What? | character, word, sentence, paragraph, document, the selection ("this", "that", "it") |
| Which one? | previous, current, next, first, last |
| Of what? | sentence, paragraph, document. Only for first and last |
| How many? | a number, 1 if none is said. "A couple of" is 2, and "a dozen" is 12 |
| Which number? | "the third word", "paragraph 3", "the second to last word" |

- **Previous and next** count from the cursor. "Previous word" is the word before the cursor.
- **First and last** count within something larger. "Last word" is the last word of the sentence, unless the phrase says more, such as "last word of the paragraph". In the same way, "last sentence" is the last one of the paragraph, and "last paragraph" the last one of the document.
- **Numbered ones** count in the same way: "the third word" is the third one of the sentence.
- **What it is in** can be somewhere else, too: "the last word of the next paragraph". That paragraph is selected first, as its own step.
- **A part of it** goes from the cursor to one side: "the rest of the paragraph", "to the start of the sentence", "everything after this", "from here to the end".
- **Plain code finds all numbers** (`PhraseNumbers`), whatever the model is. A number that counts nothing, as in "the second row", is refused. So are "a few words", because nobody knows how many, and "every paragraph", "the first and last word", and "everything except this", because commands change one place at a time.
- **Asking for more than there are** takes all there are. If there are none, the user gets feedback.

- **Lines** are refused with a suggestion, because they depend on the width of the window.
- **After "select", plain code finds searched text.** If no word after it is about commands, as in "select gold statue", all of them are words to look for. The model is not asked.
- **Searched text** works for navigate, select, and replace. "Delete banana" is refused: say "select banana", then "delete".

## Navigate

| Choice | Examples | Editor command |
|---|---|---|
| By an amount | "go back 3 words", "go right", "next paragraph" | `move`, repeated |
| By lines | "go up", "go down 3 lines", "next line" | The same as the arrow keys, because only the view knows where lines end |
| To an edge | "go to the start of the sentence", "end of the document" | `moveToEdge` |
| To searched text | "go to banana" | `find`, then `collapseSelection` |
| To a heading | "go to the next heading" | `moveToHeading` |
| To a table cell | "next cell" | `moveToCell` |

## Select

| Choice | Examples | Editor command |
|---|---|---|
| One or more units | "select the current sentence", "select the last 3 words" | `selectUnit` |
| Extend | "add the next word", "select to the end of the paragraph" | `move` or `moveToEdge`, with `extending` |
| Searched text | "select banana" | `find` |
| Everything | "select all" | `selectAll` |
| Nothing | "deselect" | `collapseSelection` |

## Change

If the phrase names a target, that is selected first, as its own step. "Bold the last word" is select, then bold. The text stays selected afterwards, so "and italic" can follow. Without a target, the change does what the same menu item or key would do.

Turning something on or off is always explicit, never a toggle. "Bold" makes text bold even if it already is, and "unbold" or "not bold" makes it regular. The same goes for the other text styles, lists, and checking items off.

| Choice | Examples | Nothing selected |
|---|---|---|
| Delete | "delete", "delete the last sentence" | Removes the character before the cursor |
| Text style | "bold", "unbold", "not italic", "underline that", "superscript" | Applies to the text entered next |
| Font, size | "change the font to Georgia", "size 18". Not "bigger" or "lighter" (ADR-0037) | Applies to the text entered next |
| Color and highlight | "make it red", "highlight that" | Applies to the text entered next |
| Clear, copy, or paste styles | "clear styles", "copy styles", "paste styles". "Style" and "formatting" work, too (ADR-0043) | As in the menus |
| Capitalization | "make that uppercase" | **Feedback:** nothing is selected |
| Paragraph style | "make this a heading", "title" | The paragraph with the cursor |
| Alignment, spacing, indent | "center this", "double space", "indent" | The paragraph with the cursor |
| Lists | "make this a bulleted list", "check this off" | The paragraph with the cursor. Checking off gives **feedback** outside a checklist |
| Cut, copy, paste | "copy that", "copy without styles", "paste", "paste 3 times", "paste without styles" | Paste works. Cut and copy give **feedback** |
| Replace | "replace banana with apple", "replace all cats with dogs", "replace cats with dogs everywhere", "replace that with apple" | The last form gives **feedback** |
| Links | "remove the link" | The link at the cursor |
| Table | "delete this row", "add a column" | The cell with the cursor. **Feedback** outside a table |

"Go" moves the cursor, and nothing else does: "go right", "go up". "Move this to the right" and "put this on the right" align the paragraph. "Move right" could mean either, so it gets **feedback**. "Move the cursor right" is fine.

## History

| Choice | Examples | Editor command |
|---|---|---|
| Undo | "scratch that", "undo", "undo the last 3 things" | `undo`, repeated. Everything one phrase did is one step, so "make it bold and italicize it" takes one "undo". **Feedback** when there is nothing to undo |
| Redo | "redo", "put it back" | `redo`, repeated. **Feedback** when there is nothing to redo |

## Always available

Matched by plain code, so they work every time.

| Phrase | What it does |
|---|---|
| "yes", "yes please", "okay", "no", "no thank you", "don't" | Answers a question, while one is open |
| "cancel", "never mind" | Drops the question |
| "again" | Repeats the last command |
| "what can I say?" | Shows some examples |
| "dictation mode", "command mode" | [Switches the mode](#switching-modes) |
| "pause listening", "resume listening" | [Pauses, and goes on](#pausing) |

In dictation mode, only the phrases in [While dictating](#while-dictating) and marks are special. Everything else is written.

One phrase can hold several commands: "select the last sentence and make it bold". If any part is not understood, none of it runs. An interjection is not a part: "whoops, undo" is one command. Neither is a reason: "the last word is wrong, delete it" deletes the last word, once. After words to look for, a color or another name goes on with them: "select black and white".
