import AppKit
import DiagnosticLog
import EditorUI
import VoiceUI

/// The app's debug log. It is one file for all documents, and stays on this Mac unless the user exports it.
@MainActor
final class Diagnostics: NSObject {
    static let shared = Diagnostics()
    static let build = BuildRecord(contentsOf: Bundle.main.url(forResource: "Build", withExtension: "plist"))

    let recorder: VoiceRecorder
    private let window: DebugLogWindow
    var log: DiagnosticLog { recorder.log }

    private override init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let context = ["version": version, "build": Self.build?.summary].compactMapValues(\.self)
        recorder = VoiceRecorder(log: DiagnosticLog(url: .applicationSupportDirectory.appending(path: "tbird/Debug Log.json"), context: context))
        window = DebugLogWindow(recorder: recorder)
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(finishSaving), name: NSApplication.willTerminateNotification, object: nil)
    }

    /// For the Help menu.
    func exportItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Export Debug Log…", action: #selector(export(_:)), keyEquivalent: "")
        item.target = self
        return item
    }

    func showLog() { window.show() }

    @objc private func export(_ sender: Any?) { window.export() }

    @objc private func finishSaving() { log.finishSaving() }
}
