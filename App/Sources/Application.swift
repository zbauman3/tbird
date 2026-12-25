import AppKit

/// Lets every document finish what was said before the app quits. By the time an app delegate is asked,
/// AppKit has saved the documents already.
@objc(Application)
final class Application: NSApplication {
    override func terminate(_ sender: Any?) {
        let listening = NSDocumentController.shared.documents.compactMap { $0 as? Document }.filter(\.voice.isListening)
        guard !listening.isEmpty else { return super.terminate(sender) }
        let group = DispatchGroup()
        for document in listening {
            group.enter()
            document.stopListening { group.leave() }
        }
        group.notify(queue: .main) { super.terminate(sender) }
    }
}
