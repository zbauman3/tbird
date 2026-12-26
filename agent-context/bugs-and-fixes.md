# Bugs & Fixes

- **A recovered import can lose its name:** import a file, do not save it, let tbird crash, and then start tbird by opening another file. The text comes back, but the document is called "Untitled". Started by itself, tbird keeps the name. It is in the state of the window (`Document.encodeRestorableState`), which macOS probably skips in that case.
- **A blank document can ask to be saved:** in a new document, say something that shows up while it is being spoken but is not kept, such as a command. The document stays marked as changed, so closing it asks whether to keep it. `Document.showUnfinishedText` marks the change and nothing takes it back. Saving during speech relies on that mark, so a fix has to keep it right in that case.
