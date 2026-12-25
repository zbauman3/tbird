# Bugs & Fixes

- **A recovered import can lose its name:** import a file, do not save it, let tbird crash, and then start tbird by opening another file. The text comes back, but the document is called "Untitled". Started by itself, tbird keeps the name. It is in the state of the window (`Document.encodeRestorableState`), which macOS probably skips in that case.
