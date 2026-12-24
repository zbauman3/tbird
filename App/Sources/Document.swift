import AppKit
import EditorCore
import EditorUI

/// A tbird document. `DocumentFile` defines the file format.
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
        return try DocumentFile.data(for: session.document)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let document = try DocumentFile.document(from: data)
        // AppKit calls this on the main thread because concurrent reading is off by default.
        MainActor.assumeIsolated {
            session.replaceDocument(document)
        }
    }
}
