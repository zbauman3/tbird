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
- [ ] Keep formatting when pasting from apps that only offer HTML, such as some browsers. Today it arrives as plain text.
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

**Still to check by hand:** the File > Browse All Versions screen, full screen, dragging text within a document, Copy as Markdown and Paste from Markdown, the Share menu, spelling suggestions in the right-click menu, and a real session with VoiceOver on.

Voice work starts after all of these stages. Until then, build every feature so voice can use it later: each action is an `EditorCore` command that can be run, checked for availability, and described without the UI.

## Future decisions

- [ ] Which speech-to-text engine should tbird use? Start with Apple's on-device speech recognition and compare alternatives.

## In-progress research and ideas

### Mapping speech to commands in edit mode

Voice input has a write mode and an edit mode (see ADR-0005 in [adr.md](adr.md)). Edit mode accepts natural language, so we need a cheap, local way to map speech onto the editor's commands. For example, "Select the last sentence. Delete." becomes:

1. Selection: from the cursor back one sentence
2. Backspace

**Current plan:** use a fine-tuned Laya model (ADR-0006) to walk a modal decision tree (ADR-0007). Select first, then act on the selection. Findings so far are in [explorations.md](explorations.md).

**Open questions:**

- [ ] What states does edit mode have, what can the user do in each one, and how do they move between them or back out?
- [ ] Does offering Laya only the actions available in the current state make choosing the action more accurate?
- [ ] How does it do on real phrases and real transcribed speech from the person who will use it?
- [ ] How do we catch commands that are not in the tree? "Replace banana with apple" was taken as a delete.
- [ ] When should the app ask before running a command? The prototype asks below 80% confidence, and always before deleting the whole document.
- [ ] How do we run it natively in Swift?
- [ ] How do we handle free text, such as the words in a find and replace?
- [ ] How does the user switch between modes?
- [ ] What should "delete" do when nothing is selected?
