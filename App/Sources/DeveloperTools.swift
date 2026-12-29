import AppKit
import VoiceUI

/// Tools for working on tbird, in Help > Developer Tools. To add one, add an item here.
@MainActor
final class DeveloperTools: NSObject {
    static let shared = DeveloperTools()

    private let speechSimulator = SpeechSimulator {
        // While a window without a document is in front, such as the debug log, the document behind it counts.
        let front = NSDocumentController.shared.currentDocument ?? NSApp.orderedDocuments.first
        guard let document = front as? Document else { return nil }
        return SpeechSimulator.Target(name: document.displayName, voice: document.voice, transcriber: document.transcriber)
    }

    func items() -> [NSMenuItem] {
        let simulate = NSMenuItem(title: "Simulate Speech…", action: #selector(simulateSpeech(_:)), keyEquivalent: "d")
        simulate.keyEquivalentModifierMask = [.command, .control, .option]
        simulate.target = self
        let log = NSMenuItem(title: "Debug Log", action: #selector(showLog(_:)), keyEquivalent: "")
        log.target = self
        return [simulate, log]
    }

    @objc private func simulateSpeech(_ sender: Any?) { speechSimulator.show() }

    @objc private func showLog(_ sender: Any?) { Diagnostics.shared.showLog() }
}
