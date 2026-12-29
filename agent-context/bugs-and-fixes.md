# Bugs & Fixes

Nothing known right now.

## Maybe not bugs

Behavior that could be right as it is. Do not change it until the project owner has decided.

- **Late words go where the cursor is by then:** a phrase is only final about 2 seconds after it was said, and then it goes where the cursor is. Say "apples" and press Return right away, and it lands on the next line. Select a word right after speaking, and the phrase replaces it.
  - **Status:** undecided since 2026-12-28. The project owner thinks that this may be the right behavior. See how it feels in daily use.
  - **If it should change:** writing the unfinished words into the document as soon as something else happens is not enough, because they are up to a second behind the voice. What was said before that moment belongs to the old place, and the rest to the new one. `SpokenWords` knows when each word was said, and `VoiceSession` already uses that for looks (ADR-0055), so a phrase could be split the same way.
