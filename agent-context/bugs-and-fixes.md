# Bugs & Fixes

- **A recovered import can lose its name:** import a file, do not save it, let tbird crash, and then start tbird by opening another file. The text comes back, but the document is called "Untitled". Started by itself, tbird keeps the name. It is in the state of the window (`Document.encodeRestorableState`), which macOS probably skips in that case.
- In the sentence "I was walking through a forest that was dark and winding when I came upon a gold statue with a large, fat man on top of it." When you're in command mode and say "select gold statue" it does not work.

## Maybe not bugs

Behavior that could be right as it is. Do not change it until the project owner has decided.

- **Late words go where the cursor is by then:** a phrase is only final about 2 seconds after it was said, and then it goes where the cursor is. Say "apples" and press Return right away, and it lands on the next line. Select a word right after speaking, and the phrase replaces it.
  - **Status:** undecided since 2026-12-28. The project owner thinks that this may be the right behavior. See how it feels in daily use.
  - **If it should change:** writing the unfinished words into the document as soon as something else happens is not enough, because they are up to a second behind the voice. What was said before that moment belongs to the old place, and the rest to the new one. `Recognizer` knows when each word was said, so `Transcriber` needs a way to split a phrase at a moment.
