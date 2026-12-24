import AppKit
import EditorCore
import EditorUI
import UniformTypeIdentifiers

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

    /// Fills a new document with imported content. Saving it makes a new `.tbird` file.
    func load(_ document: RichDocument, name: String) {
        session.replaceDocument(document)
        displayName = name
        updateChangeCount(.changeDone)
    }

    /// Saves a copy in another format. The menu item says which.
    @objc func exportCopy(_ sender: Any?) {
        guard let title = (sender as? NSMenuItem)?.title.replacingOccurrences(of: "…", with: ""),
              let converter = Formats.all.first(where: { $0.title == title }), let write = converter.write,
              let window = windowForSheet else { return }
        session.endTyping()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(converter.typeIdentifier)].compactMap { $0 }
        panel.nameFieldStringValue = (displayName as NSString).deletingPathExtension + "." + converter.fileExtension
        panel.beginSheetModal(for: window) { [self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try write(session.document).write(to: url, options: .atomic)
            } catch {
                presentError(error, modalFor: window, delegate: nil, didPresent: nil, contextInfo: nil)
            }
        }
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
