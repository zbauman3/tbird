import AppKit
import EditorCore
import EditorUI

/// A tbird document. Saves plain text until the file format is added.
@objc(Document)
final class Document: NSDocument {
    private lazy var session = EditorSession(undoManager: undoManager ?? UndoManager())

    override class var autosavesInPlace: Bool { true }

    override func makeWindowControllers() {
        let window = NSWindow(contentViewController: EditorViewController(session: session))
        window.setContentSize(NSSize(width: 820, height: 620))
        window.center()
        addWindowController(NSWindowController(window: window))
    }

    override func data(ofType typeName: String) throws -> Data {
        session.endTyping()
        return Data(session.document.text.utf8)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        // AppKit calls this on the main thread because concurrent reading is off by default.
        MainActor.assumeIsolated {
            session.replaceDocument(RichDocument(text: text))
        }
    }
}
