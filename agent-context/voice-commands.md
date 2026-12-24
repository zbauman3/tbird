# Voice command tree

**Status:** draft, under discussion. This describes what can be said in command mode and which editor commands it leads to. Insert (tables, links, new paragraphs) and Document (save, zoom, print) are left out for now.

## How a phrase is handled

1. Plain code checks for the [always available](#always-available) phrases. These never reach the model.
2. The model answers one question at a time, starting with the branch. It always sees the same choices, whatever the state of the document.
3. Plain code reads numbers, such as "3 words", and quoted or searched text, such as the word in "go to banana".
4. The app asks the editor whether the command applies (`canPerform`). If it does, it runs. If not, nothing changes and the user is told why, and what to say instead.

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
| What? | character, word, sentence, paragraph, document, heading, searched text, the selection ("this", "that", "it") |
| Which one? | previous, current, next, first, final |
| How many? | a number, 1 if none is said |

## Navigate

| Choice | Examples | Editor command |
|---|---|---|
| By an amount | "go back 3 words", "next paragraph" | `move`, repeated |
| To an edge | "go to the start of the sentence", "end of the document" | *missing: `move` goes on to the previous sentence when already at the start* |
| To searched text | "go to banana" | `find`, then `collapseSelection` |
| To a heading | "go to the next heading" | *missing* |

## Select

| Choice | Examples | Editor command |
|---|---|---|
| One unit | "select the current sentence" | `selectUnit` |
| Several units | "select the last 3 words" | *missing: `selectUnit` takes one* |
| Extend | "add the next word", "select to the end of the paragraph" | `move` with `extending` |
| Searched text | "select banana" | `find` |
| Everything | "select all" | `selectAll` |
| Nothing | "deselect" | `collapseSelection` |

## Change

If the phrase names a target, that is selected first, as its own step. "Bold the last word" is select, then bold. Without a target, the change does what the same menu item or key would do.

| Choice | Examples | Nothing selected |
|---|---|---|
| Delete | "delete", "delete the last sentence" | Removes the character before the cursor |
| Text style | "bold", "not italic", "underline that", "superscript" | Applies to the text entered next |
| Weight, font, size | "make it lighter", "bigger", "size 18" | Applies to the text entered next |
| Color and highlight | "make it red", "highlight that" | Applies to the text entered next |
| Clear or copy style | "clear formatting", "copy style", "paste style" | As in the menus |
| Capitalization | "make that uppercase" | **Feedback:** nothing is selected |
| Paragraph style | "make this a heading", "title" | The paragraph with the cursor |
| Alignment, spacing, indent | "center this", "double space", "indent" | The paragraph with the cursor |
| Lists | "make this a bulleted list", "check this off" | The paragraph with the cursor. Checking off gives **feedback** outside a checklist |
| Cut, copy, paste | "copy that", "paste" | Paste works. Cut and copy give **feedback** |
| Replace | "replace banana with apple" | Needs free text. Later |
| Table | "delete this row", "add a column" | The cell with the cursor. **Feedback** outside a table |

## History

| Choice | Examples | Editor command |
|---|---|---|
| Undo | "undo", "undo the last 3 things" | `undo`, repeated. **Feedback** when there is nothing to undo |
| Redo | "redo", "put it back" | `redo`, repeated. **Feedback** when there is nothing to redo |

## Always available

Matched by plain code, so they work every time.

| Phrase | What it does |
|---|---|
| "cancel", "never mind" | Drops the current phrase or question |
| "stop listening" | Turns the microphone off |
| "start writing" | Switches to writing mode |
| "what can I say?" | Shows what works right now |

## Open questions

- [ ] Does "last word" mean the one before the cursor, or the final one in the document? The prototype took it as the one before the cursor.
- [ ] Should "bold" on bold text turn it off, as the keyboard does, or leave it bold? "Not bold" turns it off either way.
- [ ] Does a target stay selected after a change, so that "bold the last word" can be followed by "and italic"?
