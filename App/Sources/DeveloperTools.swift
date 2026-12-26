import AppKit
import ControlGallery
import VoiceUI

/// Tools for working on tbird, in Help > Developer Tools. To add one, add an item here.
@MainActor
final class DeveloperTools: NSObject, NSMenuItemValidation {
    static let shared = DeveloperTools()

    private let speechSimulator = SpeechSimulator {
        // While a window without a document is in front, such as the debug log, the document behind it counts.
        let front = NSDocumentController.shared.currentDocument ?? NSApp.orderedDocuments.first
        guard let document = front as? Document else { return nil }
        return SpeechSimulator.Target(name: document.displayName, voice: document.voice, transcriber: document.transcriber)
    }

    private let controlGallery = ControlGallery()

    func items() -> [NSMenuItem] {
        let simulate = NSMenuItem(title: "Simulate Speech…", action: #selector(simulateSpeech(_:)), keyEquivalent: "d")
        simulate.keyEquivalentModifierMask = [.command, .control, .option]
        simulate.target = self
        let log = NSMenuItem(title: "Debug Log", action: #selector(showLog(_:)), keyEquivalent: "")
        log.target = self
        let gallery = NSMenuItem(title: "Control Gallery", action: #selector(showControlGallery(_:)), keyEquivalent: "")
        gallery.target = self
        let models = NSMenuItem(title: "Voice Model", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Voice Model")
        menu.items = VoiceModels.shared.all.map { model in
            let item = NSMenuItem(title: model.title, action: #selector(chooseVoiceModel(_:)), keyEquivalent: "")
            item.representedObject = model.id
            item.target = self
            return item
        }
        models.submenu = menu
        return [simulate, log, gallery, models]
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseVoiceModel(_:)) {
            item.state = item.representedObject as? String == VoiceModels.shared.chosen.id ? .on : .off
        }
        return true
    }

    @objc private func simulateSpeech(_ sender: Any?) { speechSimulator.show() }

    @objc private func showLog(_ sender: Any?) { Diagnostics.shared.showLog() }

    @objc private func showControlGallery(_ sender: Any?) { controlGallery.show() }

    @objc private func chooseVoiceModel(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        VoiceModels.shared.choose(id)
    }
}
