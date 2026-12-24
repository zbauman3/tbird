import AppKit
import VoiceCommands

/// The Voice menu. Its items act on the document in front.
@MainActor
enum VoiceMenu {
    static func items() -> [NSMenuItem] {
        let listen = NSMenuItem(title: "Start Listening", action: #selector(Document.toggleListening(_:)), keyEquivalent: "l")
        listen.keyEquivalentModifierMask = [.command, .option]
        let pause = NSMenuItem(title: "Pause Listening", action: #selector(Document.togglePause(_:)), keyEquivalent: "")
        return [listen, pause, .separator(), mode("Dictation", .dictation), mode("Commands", .command)]
    }

    private static func mode(_ title: String, _ mode: VoiceMode) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(Document.useVoiceMode(_:)), keyEquivalent: "")
        item.representedObject = mode.rawValue
        return item
    }
}
