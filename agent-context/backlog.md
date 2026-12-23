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

### Mapping speech to commands in edit mode

Voice input has a write mode and an edit mode (see ADR-0005 in [adr.md](adr.md)). Edit mode accepts natural language, so we need a cheap, local way to map speech onto the editor's commands. For example, "Select the last sentence. Delete." becomes:

1. Selection: from the cursor back one sentence
2. Backspace

**Current plan:** use a small, fast decision model that works in two stages:

1. Parse the speech into high-level commands, such as select, delete, or format.
2. Walk the tree of commands under each one, such as the selection range or bold text.

**Open questions:**

- [ ] Which decision model should we use? "Laya" is the leading candidate. A [prototype](../experiments/laya/README.md) got 94% of 50 unseen typed phrases fully right after fine-tuning, against 78% untrained and 74% for keyword matching, at about 95 ms per command.
- [ ] How does it do on real phrases and real transcribed speech from the person who will use it?
- [ ] How do we catch commands that are not in the tree? "Replace banana with apple" was taken as a delete.
- [ ] When should the app ask before running a command? The prototype asks below 80% confidence, and always before deleting the whole document.
- [ ] How do we run it natively in Swift?
- [ ] How do we handle free text, such as the words in a find and replace?
- [ ] How does the user switch between modes?
