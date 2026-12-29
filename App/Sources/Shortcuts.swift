import AppKit
import EditorUI
import KeyMapping

/// Shortcut mode: which actions keys can run, and how they run in a document. `KeyMapping` does the rest.
@MainActor
enum Shortcuts {
    static let map = KeyMap()
    static let menu = KeyModeMenu(map: map)

    /// What keys can do besides editing. The IDs are saved, so do not change them.
    private struct AppAction {
        let id: String, path: [String], run: @MainActor (Document) -> Void
    }

    private static let appActions = [
        AppAction(id: "Voice/Listen", path: ["Voice", "Start or Stop Listening"]) { $0.toggleListening(nil) },
        AppAction(id: "Voice/Pause", path: ["Voice", "Pause or Resume Listening"]) { if $0.voice.isListening { $0.togglePause(nil) } else { NSSound.beep() } },
        AppAction(id: "Voice/Mode", path: ["Voice", "Switch Between Dictation and Commands"]) { $0.voice.mode = $0.voice.mode == .dictation ? .command : .dictation },
        AppAction(id: "Voice/Dictation", path: ["Voice", "Dictation"]) { $0.voice.mode = .dictation },
        AppAction(id: "Voice/Commands", path: ["Voice", "Commands"]) { $0.voice.mode = .command },
        AppAction(id: "Shortcuts/Leave", path: ["Leave Shortcut Mode"]) { _ in map.isOn = false },
    ]

    static let actions = EditorAction.all.map { KeyAction(id: $0.id, path: $0.path) }
        + appActions.map { KeyAction(id: $0.id, path: $0.path) }

    /// Lets the keys of a document do what the user chose.
    static func follow(_ editor: EditorViewController, of document: Document) {
        editor.interceptKey = { [weak editor, weak document] event in
            switch map.meaning(of: event) {
            case .usual: return false
            case .nothing: return true
            case .action(let id):
                if let editor, let document { run(id, in: editor, of: document, isRepeat: event.isARepeat) }
                return true
            }
        }
    }

    private static func run(_ id: String, in editor: EditorViewController, of document: Document, isRepeat: Bool) {
        if let action = EditorAction.with(id: id) {
            // As menus do, for something that does not apply right now.
            if !isRepeat || action.repeats, !editor.perform(action), !isRepeat { NSSound.beep() }
        } else if let action = appActions.first(where: { $0.id == id }) {
            if !isRepeat { action.run(document) }
        } else {
            NSSound.beep()
        }
    }
}
