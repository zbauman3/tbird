# tbird

## Description

tbird is a native macOS writing environment built around voice. It is designed for people who find typing difficult.

It has two layers:

1. **Rich text editor:** a full-fledged editor with a core feature set very similar to Google Docs.
2. **Voice:** speech-to-text dictation and voice controls layered on top of the editor, just as rich and full-featured as the GUI.

Where practical, keep the underlying pieces generic so their concepts can be reused in other projects.

## Project context

Planning documents live in `agent-context/`. Read the relevant ones before starting work, and keep them up to date:

- [features.md](agent-context/features.md): features and ideas that have not been explored yet.
- [backlog.md](agent-context/backlog.md): future work, open decisions, and research in progress.
- [adr.md](agent-context/adr.md): completed work and settled decisions.

Items move from features to backlog when we start exploring them, then from backlog to ADR once completed or decided.
