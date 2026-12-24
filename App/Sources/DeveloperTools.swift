import AppKit
import VoiceUI

/// Tools for working on tbird, in Help > Developer Tools. To add one, add an item here.
@MainActor
final class DeveloperTools: NSObject {
    static let shared = DeveloperTools()

    private let speechSimulator = SpeechSimulator {
        guard let document = NSDocumentController.shared.currentDocument as? Document else { return nil }
        return SpeechSimulator.Target(name: document.displayName, voice: document.voice, transcriber: document.transcriber)
    }

    func items() -> [NSMenuItem] {
        let simulate = NSMenuItem(title: "Simulate Speech…", action: #selector(simulateSpeech(_:)), keyEquivalent: "d")
        simulate.keyEquivalentModifierMask = [.command, .control, .option]
        simulate.target = self
        return [simulate]
    }

    @objc private func simulateSpeech(_ sender: Any?) { speechSimulator.show() }
}
