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

## Future decisions

- [ ] Which speech-to-text engine should tbird use? Start with Apple's on-device speech recognition and compare alternatives.
- [ ] Which file format should documents use? The scaffold saves plain text for now.

## In-progress research and ideas

### Write mode and edit mode

The user can switch between two voice modes:

- **Write mode:** speech is dictated into the document.
- **Edit mode:** speech is treated as commands that trigger editor functionality.

Edit mode accepts natural language, so we need a cheap, local way to map speech onto the editor's commands. For example, "Select the last sentence. Delete." becomes:

1. Selection: from the cursor back one sentence
2. Backspace

**Current plan:** use a small, fast decision model that works in two stages:

1. Parse the speech into high-level commands, such as select, delete, or format.
2. Walk the tree of commands under each one, such as the selection range or bold text.

**Open questions:**

- [ ] Which decision model should we use? "Laya" is the leading candidate.
- [ ] How does the user switch between modes?
