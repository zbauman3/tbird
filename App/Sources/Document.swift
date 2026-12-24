import AppKit
import EditorCore
import EditorUI

/// A tbird document. `DocumentFile` defines the file format.
@objc(Document)
final class Document: NSDocument {
    private lazy var session = EditorSession(undoManager: undoManager ?? UndoManager())

    private var toolbar: EditorToolbar?

    override class var autosavesInPlace: Bool { true }

    override func makeWindowControllers() {
        let content = DocumentViewController(session: session)
        let toolbar = EditorToolbar(editor: content.editor)
        self.toolbar = toolbar
        let window = NSWindow(contentViewController: content)
        window.toolbar = toolbar.toolbar
        window.styleMask.insert(.fullSizeContentView)
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 1120, height: 720))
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
