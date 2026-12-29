# tbird

## Description

tbird is a native macOS writing environment built around voice. It is designed for people who find typing difficult.

It has two layers:

1. **Rich text editor:** a full-fledged editor with a core feature set very similar to Google Docs.
2. **Voice:** speech-to-text dictation and voice controls layered on top of the editor, just as rich and full-featured as the GUI.

Where practical, keep the underlying pieces generic so their concepts can be reused in other projects.

## Engineering ethos

### Modularity

Modularity is the first and most important principle. Prioritize it at every stage: planning, building, editing, and updating. A modular system makes new features easier to add.

- Give each part of the system clear boundaries.
- Expose clear APIs between parts.
- Document the contracts those APIs rely on.

### Do the right thing, even when it's hard

When the choice is between a quick-fix hack and rearchitecting a subsystem, spend the time and build it right.

### Build a "Mac-assed Mac app"

If a user would expect a feature or action to work, it should work, and it should work the way it does in other Mac apps and in macOS itself. tbird should feel like it belongs on the Mac, not like a port or a web page in a window.

- **Use what the system provides.** Prefer standard macOS controls, text behavior, and services over custom replacements.
- **Honor conventions.** Standard keyboard shortcuts, a complete menu bar, contextual menus, drag and drop, copy and paste, and undo and redo should all behave as expected.
- **Behave like a Mac document app.** Support multiple windows, tabs, full screen, autosave, versions, and state restoration in the usual way.
- **Respect the user's settings.** Follow system preferences such as appearance, accent color, text size, language, and accessibility options.
- **Integrate with the system.** Work well with features such as VoiceOver, Services, Spotlight, Shortcuts, and the share menu.
- **Sweat the small details.** When unsure how something should behave, check how Apple's own apps and the Human Interface Guidelines handle it.

**Intentional exception: voice.** Voice is what sets tbird apart, so we build much of that experience ourselves instead of relying on what macOS provides. Deviate from the system's voice conventions where it makes tbird better, but keep it reasonable: voice features should still feel predictable and at home on the Mac.

**Caveat:** small, expected behaviors can simply be added. Confirm large-scale features with the project owner before adding them.

## Tech stack

- **Platform:** macOS 27.3 or later
- **Language:** Swift 6
- **UI:** AppKit for document windows and the text editor (`NSDocument`, TextKit 1), SwiftUI for the format bar, panels, and settings
- **Project:** a standard Xcode project with a local Swift package, and no third-party project tools
- **Updates:** [Sparkle](https://sparkle-project.org), the only outside library in the app

## Project structure

A thin app target sits on top of a local Swift package. Each module has its own test target.

- `EditorCore`: document model and editing commands, with no UI. All changes go through `EditorSession.perform(_:)`
- `BarControls`: SwiftUI buttons, menus, and fields for a bar of controls that all have one size, which can change. Knows nothing about tbird
- `EditorUI`: text view, menus, and the format bar, a SwiftUI strip below the title bar (ADR-0040). `EditorSettings` keeps the user's choices
- `WordFormat`, `MarkdownFormat`, and `HTMLFormat`: import and export for one outside format each. Only `App/Sources/Formats.swift` knows which formats exist
- `SpeechInput`: the protocol for anything that delivers spoken phrases, so engines can be swapped, and a stand-in for typed phrases
- `AppleSpeech`: the microphone, and speech to text with the recognizers of macOS
- `DiagnosticLog`: remembers what was asked, what went wrong, and what worked next, in one file. Knows nothing about tbird
- `Decisions`: a generic question with choices, and a model that picks one. Knows nothing about tbird
- `LayaModel`: answers such questions with Laya, a small model that runs in the app
- `SpokenText`: finds punctuation and white space that is said by name, such as "comma" and "new line". Knows nothing about tbird
- `VoiceCommands`: the command tree, `VoiceSession`, which turns phrases into text or editing commands, and `DictationWriter`, which fits text to its surroundings
- `MCPServer`: offers tools to AI apps with the Model Context Protocol, and carries calls from a helper process to the running app. Knows nothing about tbird
- `DocumentTools`: the tools that let AI apps read and change open documents, and `FormatMerge`, which keeps what Markdown cannot show
- `VoiceUI`: the microphone and pause buttons, the voice mode switch, the status bar, and the developer tools Simulate Speech and Debug Log. `VoiceRecorder` writes what voice reports into the log
- `HelpCenter`: the window of Help > tbird Help, and its articles, which are Markdown files in `Articles/`. `HelpArticle.all` lists them (ADR-0048). `HelpTools` lets AI apps read them (ADR-0056)
- `SettingsWindow`: the window of tbird > Settings…, made from a list of pages. Knows nothing about them. Only `App/Sources/AppSettings.swift` knows which pages exist (ADR-0053)
- `KeyMapping`: shortcut mode, in which keys run actions that the user chose instead of typing, and its settings page. Knows nothing about tbird. `App/Sources/Shortcuts.swift` connects it (ADR-0054)
- `SoftwareUpdate`: finds and installs new versions with Sparkle. Knows nothing about tbird

- `Benchmark`: a command line program that measures the speed of everything above

**Key rule:** menus, shortcuts, voice, and AI apps all trigger the same commands in `EditorCore`. Never implement an editing action separately for one input method.

Large types are split by topic into files such as `EditorTextView+Clipboard.swift`. What several outside formats need, such as reading numbers and colors, is in `EditorCore/FormatValues.swift`.

`tools/claude-extension/` is what tbird > AI Access > Add to Claude Desktop… installs. The app target lives in `App/`, and the package lives in `TbirdKit/`. `tools/voice-model/` trains the models for voice commands, and `tools/release/` publishes versions. Only `App/Sources/VoiceModels.swift` knows which models exist.

`App/AppIcon.icon` is the app icon. Open it in Icon Composer to change it, then run `tools/export-logo.sh` for the README, the extension, and the icon for development (ADR-0032). That one is `App/AppIcon-Development.icon`, which has a hammer. Every build has it, except published versions.

## Build, run, and test

After a fresh clone, get the voice model (about 750 MB). Without it, tbird only knows the listed wordings of commands:

```bash
tools/voice-model/fetch.sh
```

Build the app:

```bash
xcodebuild -project tbird.xcodeproj -scheme tbird -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

Run it:

```bash
open build/Build/Products/Release/tbird.app
```

This is a Release build, which is what people should use. Debug builds, such as those Xcode runs, are for finding problems: long documents feel slower in them.

Run all module tests:

```bash
swift test --package-path TbirdKit
```

Try the tools for AI apps without an AI app. Each line of input is one request:

```bash
echo '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | build/Build/Products/Release/tbird.app/Contents/MacOS/tbird --assistant-tools
```

Measure how long everything takes, from typing to the tools for AI apps, in a long made-up document. Do this before and after a change that could make something slower:

```bash
swift run -c release --package-path TbirdKit benchmark
```

The start of `TbirdKit/Sources/Benchmark/main.swift` lists its options, such as `only=type` and `1500` for the number of paragraphs.

In Xcode, the `tbird` scheme builds, runs, and tests everything.

## Signing

Without a certificate, builds work, but macOS takes each one for a new app and asks for the microphone again. To avoid that, make an Apple Development certificate in Xcode > Settings > Accounts, and then `App/Signing.local.xcconfig`, which git ignores:

```
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = <your team ID>
```

`App/App.xcconfig` includes it. Never commit the team ID. Published versions are signed with this certificate, too, but not checked by Apple (ADR-0046), so anyone who inspects a download can see who signed it.

## Releases

People install tbird from [GitHub releases](https://github.com/zbauman3/tbird/releases), and tbird > Check for Updates… gets every later version from there (ADR-0046). One command does everything, from testing to publishing:

```bash
tools/release/release.sh 0.2.0
```

**Before you run it**

1. Ask the project owner. Publishing is public, and the person who uses tbird gets it.
2. Choose the version. While it starts with 0, raise the middle number for new features and the last one for fixes: 0.1.0, 0.1.1, 0.2.0. Do not change `App/Version.xcconfig` or add a tag yourself: the command does both.
3. Write `tools/release/notes/0.2.0.md`, a few lines of Markdown about what is new. tbird shows them in the update window, so write for the person who uses it, not for developers.
4. Commit and push everything. It only works from a clean `main`.

**What it does:** It checks all of the above, runs all tests, sets the version, builds, signs, and packs tbird. It then makes a small update for each of the last three versions that have the same voice model, and checks that installed copies will accept the files. Then it tags the commit, uploads to a draft, compares the uploaded files with the ones here, and publishes. Last of all it commits `appcast.xml`. That file is what installed copies read, so nobody hears about a version before it is complete.

- It uploads about 800 MB, because of the voice model, so run it in the background.
- macOS may ask whether `generate_appcast` can use the key for updates. Only the owner can answer. "Always Allow" stops it from asking again, until Sparkle is updated.
- `--prepare` before the version stops before anything is published. The files are in `build/releases/`.
- Versions with another voice model get no small update, because comparing two models takes about 45 minutes. `--no-deltas` before the version skips the small updates for all versions, so everyone downloads all of tbird. Files that are ready already are used as they are, with or without small updates.

**When something goes wrong**

- *It stopped partway:* fix what it says, commit, and run the same command again. It goes on from there. If the tag is on GitHub already and the fix needed a commit, use the next version instead.
- *A published version is bad:* publish a higher one with the fix. Installed copies never go back. To stop offering the bad one in the meantime, revert the commit "Offer version …" and push.
- *Someone cannot update:* ask for Help > Export Debug Log…, which has the reason under "Update failed". tbird has to be in the Applications folder. Replacing it by hand with the newest download always works, and keeps documents and settings.

**Never change these.** Copies that are installed already depend on them, and would be cut off from updates:

- The address of `appcast.xml`. That rules out renaming the repository, its `main` branch, or that file, and making the repository private.
- `SUPublicEDKey` in `App/Info.plist`, and the bundle identifier.

**The key for updates:** Installed copies only accept updates that are signed with one private key. It is in the login Keychain of the owner's Mac, under the account `tbird`, and nowhere in the repository. Without it, nobody can be updated anymore, so it needs a backup. This writes it to a file, whose content belongs in a password manager. Delete the file right after:

```bash
TbirdKit/.build/artifacts/sparkle/Sparkle/bin/generate_keys --account tbird -x ~/Desktop/tbird-update-key
```

On a new Mac, `-f` in place of `-x` puts it back. Never print the key, and never commit it.

**Builds for development** have no Check for Updates…, so that a published version never replaces them, and an icon with a hammer. "With changes" after the commit in tbird > About tbird means that a build has edits that were never committed. Do not hand out such a build.

`App/Version.xcconfig` is the only place that sets the version. Every build also records its commit, and the About window shows both.

## Workflow

- Commit each distinct piece of work separately.
- Commit at sensible points, when the work is complete and passes its tests, and push right after each commit.
- Work directly on `main` for most work that is meant to be kept.
- Use a branch for large, exploratory pieces of work.

## Project context

Planning documents live in `agent-context/`. Read the relevant ones before starting work, and keep them up to date:

- [features.md](agent-context/features.md): features and ideas that have not been explored yet.
- [google-docs-features.md](agent-context/google-docs-features.md): the features tbird supports, chosen from what Google Docs offers. Check it to see what is in scope.
- [backlog.md](agent-context/backlog.md): future work, open decisions, and research in progress.
- [bugs-and-fixes.md](agent-context/bugs-and-fixes.md): known bugs. Take an item out once it is fixed.
- [voice-commands.md](agent-context/voice-commands.md): what can be said in command mode, and the editor commands it leads to.
- [tuning-voice.md](agent-context/tuning-voice.md): how to change what voice understands. Read it before touching the command tree or its model.
- [explorations.md](agent-context/explorations.md): findings from experiments and prototypes.
- [adr.md](agent-context/adr.md): completed work and settled decisions.

Items move from features to backlog when we start exploring them, then from backlog to ADR once completed or decided.
