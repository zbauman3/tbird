# Bugs & Fixes

- **A recovered import can lose its name:** import a file, do not save it, let tbird crash, and then start tbird by opening another file. The text comes back, but the document is called "Untitled". Started by itself, tbird keeps the name. It is in the state of the window (`Document.encodeRestorableState`), which macOS probably skips in that case.
- **The page sometimes turns a bit gray:** seen once, on 2026-12-28, in a blank document in light mode while the Mac was in dark mode, after the button size was changed. The cause is not known, and the project owner could not make it happen again.
  - **What it looks like:** the page and the space beside it are about 9% darker, from the format bar down, and at first behind the bar, too. Parts turn white again when they are drawn again, such as around the cursor. So the tint seems to be in what was already drawn, not in a view on top. The colors would also fit the light page with about 10% of the dark one mixed in.
  - **Ruled out:** in a test window with the same editor and bar, but without the rest of the app, none of these did it: changing the button size (also from the real menu bar), opening the View menu, switching to another app and back, switching between light and dark, and the find bar.
  - **Next time:** leave the window as it is and take a picture of all of it. Note what happened just before, and whether typing or scrolling clears it. Then look at what only the app does, such as `Document` and its window.

## Maybe not bugs

Behavior that could be right as it is. Do not change it until the project owner has decided.

- **Late words go where the cursor is by then:** a phrase is only final about 2 seconds after it was said, and then it goes where the cursor is. Say "apples" and press Return right away, and it lands on the next line. Select a word right after speaking, and the phrase replaces it.
  - **Status:** undecided since 2026-12-28. The project owner thinks that this may be the right behavior. See how it feels in daily use.
  - **If it should change:** writing the unfinished words into the document as soon as something else happens is not enough, because they are up to a second behind the voice. What was said before that moment belongs to the old place, and the rest to the new one. `Recognizer` knows when each word was said, so `Transcriber` needs a way to split a phrase at a moment.
