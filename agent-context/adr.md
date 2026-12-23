# Architecture Decision Records

Completed work and settled decisions, moved here from [backlog.md](backlog.md). Newest first. If a decision changes, add a new record and mark the old one as superseded.

<!-- Template:

## ADR-0001: Title

- **Date:** YYYY-MM-DD
- **Status:** Accepted | Superseded by ADR-XXXX

**Context:** Why this came up.

**Decision:** What was decided or completed.

**Consequences:** What follows from it, including trade-offs.

-->

## ADR-0005: Separate voice input into write mode and edit mode

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Speech can be text for the document or an instruction to the editor, and the app needs to know which one the user means.

**Decision:** Voice input has two modes that the user switches between. In write mode, speech is dictated into the document. In edit mode, speech is treated as natural-language commands that trigger editor functionality.

**Consequences:** Dictated words are not mistaken for commands, and the reverse. The user needs an easy way to switch modes and to tell which one is active. How to switch, and how to map speech to commands, are still open in the [backlog](backlog.md).

## ADR-0004: Keep project guidance in AGENTS.md

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Agents and people need one place to learn what tbird is and how to work on it.

**Decision:** `AGENTS.md` holds the description, ethos, stack, structure, commands, and workflow. Planning documents live in `agent-context/`.

**Consequences:** `AGENTS.md` must be updated whenever any of these change.

## ADR-0003: Share one command layer across all input methods

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Voice needs to be as capable as the GUI, and the editor's core should be reusable in other projects.

**Decision:** Menus, shortcuts, and voice all trigger the same commands in `EditorCore`.

**Consequences:** Voice can keep up with the GUI, and commands can be tested without a UI. Every new editing action must be defined as a command first.

## ADR-0002: Split the app into modules in a local Swift package

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Modularity is the project's most important engineering principle.

**Decision:** Use a thin app target plus a local Swift package with `EditorCore`, `EditorUI`, `Speech`, and `VoiceCommands` modules, each with its own test target. `Speech` sits behind a protocol so engines can be swapped.

**Consequences:** Boundaries are enforced by the compiler and modules can be reused. Public APIs between modules need to be designed and documented.

## ADR-0001: Build with Swift, AppKit, and SwiftUI for macOS 27.3+

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** tbird should be a truly native Mac app with a full-featured rich text editor.

**Decision:** Use Swift 6. Use AppKit (`NSDocument`, TextKit 2) for document windows and the editor, and SwiftUI for panels and settings. Require macOS 27.3 or later. Use a standard Xcode project with no third-party project tools.

**Consequences:** We get close control over text and native behavior, plus current system APIs. AppKit takes more code than SwiftUI alone, and older macOS versions are not supported.
