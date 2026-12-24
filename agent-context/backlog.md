# Backlog

Open work, open decisions, and research in progress. Items usually start in [features.md](features.md) and move here when we begin exploring them. When an item is completed or decided, remove it from here and record it in [adr.md](adr.md).

## Future work

- [ ] Scaffold the app
  - [x] Xcode project with a thin app target
  - [x] Local Swift package with the four modules and their test targets
  - [x] Minimal document window with a text view
  - [x] Confirm that the app builds, launches, and passes tests
  - [ ] Check the document window by eye: text shows, typing works, and files save and open
  - [ ] Remove the "Hello, world!" text from new documents
- [ ] Run a local MCP server in the app, so AI tools on the Mac can work with tbird. This is for later. It should use the same `EditorCore` commands as menus, shortcuts, and voice.

### Editor build plan

Proposed on 2026-12-23, not yet approved. It covers every Core feature in [google-docs-features.md](google-docs-features.md). Each stage ends with a working app.

1. [ ] **Table prototype.** On a branch, find out how to show and edit tables. This decides how the text view is built, so it comes first. See the open decision below.
2. [ ] **Document model and commands.** Paragraphs, text styles, lists, and tables in `EditorCore`, with selection and undo. Typing, menus, and shortcuts all go through commands.
3. [ ] **File format.** Save, open, autosave, version history, rename, move, and duplicate.
4. [ ] **Text formatting.** All of it, with the toolbar and Format menu.
5. [ ] **Paragraphs and lists.** Styles, alignment, spacing, indents, and every kind of list.
6. [ ] **Tables.** Insert, resize, add and delete rows and columns, and cell styling.
7. [ ] **Finding and moving.** Find and replace, links, and the document outline.
8. [ ] **Writing tools.** Spelling, grammar, autocorrect, text shortcuts, word count, emoji, and special characters.
9. [ ] **Word.** Import and export in its own module, with the screen that lists unsupported content. Markdown reuses that screen.
10. [ ] **Other formats.** Markdown files, paste, and copy. Also rich text, plain text, PDF, print, and sharing.
11. [ ] **Final checks.** VoiceOver, zoom, full screen, keyboard access, and menu search across the whole app. Each stage should also handle these as it goes.

Voice work can start after stage 4, when there are enough commands to control.

## Future decisions

- [ ] Which speech-to-text engine should tbird use? Start with Apple's on-device speech recognition and compare alternatives.
- [ ] Which file format should documents use? The scaffold saves plain text for now.
  - **Recommendation:** tbird's own `.tbird` format: one JSON file with a version number, written directly from the document model.
  - **Why:** it can hold everything tbird supports, has no outside format shaping the model, and can change safely as features are added.
  - **Trade-off:** other apps cannot open it, so sharing means exporting. Quick Look previews and Spotlight search need small extensions.
  - **Rejected:** rich text has no real place for named styles or checklists. Word would break ADR-0009. Markdown cannot hold fonts, colors, or spacing.
- [ ] How should tables work? The system's built-in text tables do not lay out as tables in TextKit 2, which tbird uses. In a quick test on macOS 27.3, the cells came out stacked as ordinary paragraphs. An Apple engineer has also said they make the text view [fall back to TextKit 1](https://developer.apple.com/forums/thread/833107). The options are building our own tables on TextKit 2, or using the older TextKit 1 with its built-in tables.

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
