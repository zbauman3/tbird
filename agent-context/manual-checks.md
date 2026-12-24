# Manual checks

Things a person needs to try in the running app, because automated tests and background checks could not cover them. Check an item off once it works. If it doesn't, add a short note under it saying what happened.

## Documents

- [ ] **Version history:** File > Browse All Versions opens, shows older versions, and can restore one. It did not open while tbird was in the background.
- [ ] **Sharing:** each choice in File > Share opens the system's share menu, and the shared file opens correctly.

## Editing

- [ ] **Dragging text:** select some text, hold the mouse on it for a moment, then drag it elsewhere in the document. It moves, and one Undo puts it back. Reported broken and fixed on 2026-12-23, so it needs another try.
- [ ] **Copy and paste menu:** the clipboard button at the start of the second row opens, and each choice works, including when pasting into and from other apps.
- [ ] **Pasting from the web:** copy from a Google Doc in Chrome and Safari, and from an ordinary website, then paste into tbird. Headings, lists, links, and tables arrive, and the text is readable in light and dark mode.
- [ ] **Pasting into Google Docs:** copy formatted text, a list, and a table from tbird, and paste them into a Google Doc.
- [ ] **Copy as Markdown:** select formatted text, choose Edit > Copy as Markdown, and paste it into a plain text app.
- [ ] **Paste from Markdown:** copy some Markdown, then choose Edit > Paste from Markdown. If something can't be kept, a list appears first.
- [ ] **Spelling suggestions:** right-click a misspelled word and choose a suggestion.

## Appearance and windows

- [ ] **Alerts in light mode:** with the Mac in dark mode, choose View > Appearance > Light, then Edit > Word Count. The alert should look light. It was dark gray in screenshots, probably only because of how they capture see-through backgrounds.
- [ ] **Format bar:** the menus in the second row (weight, letter spacing, capitalization) open and work, and the row hides and returns with View > Show Toolbar and in full screen.
- [ ] **Full screen:** View > Enter Full Screen works, and the toolbar and outline still behave.

## Accessibility

- [ ] **Outline with the keyboard:** click a heading in the outline, then use the up and down arrow keys to move between headings. Return moves to the text.
- [ ] **VoiceOver:** turn it on and spend a few minutes in a document. It should read list markers and whether items are checked, offer an action to check an item off, and list headings in the rotor.
