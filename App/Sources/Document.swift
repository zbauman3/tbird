import AppKit
import EditorCore
import EditorUI

/// A tbird document. Saves plain text until the file format is decided.
@objc(Document)
final class Document: NSDocument {
    private var content = EditorContent(text: "Hello, world!")
    private var editor: EditorViewController?

    override class var autosavesInPlace: Bool { true }

    override func makeWindowControllers() {
        let editor = EditorViewController(content: content)
        self.editor = editor
        let window = NSWindow(contentViewController: editor)
        window.setContentSize(NSSize(width: 720, height: 540))
        window.center()
        addWindowController(NSWindowController(window: window))
    }

    override func data(ofType typeName: String) throws -> Data {
        Data((editor?.content ?? content).text.utf8)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        // AppKit calls this on the main thread because concurrent reading is off by default.
        MainActor.assumeIsolated {
            content = EditorContent(text: text)
            editor?.content = content
        }
    }
}
