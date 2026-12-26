import AppKit
import EditorCore

/// Opens files in other formats as new, untitled documents, so the original is never changed. A blank
/// document in front makes way for the one that is opened.
final class DocumentController: NSDocumentController {
    override func openDocument(
        withContentsOf url: URL, display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
    ) {
        let front = NSApp.orderedDocuments.first as? Document
        let completionHandler = { (document: NSDocument?, wasOpen: Bool, error: (any Error)?) in
            if displayDocument, !wasOpen, let document, let front, front !== document, self.documents.contains(front), front.isBlank {
                front.giveWay(to: document)
            }
            completionHandler(document, wasOpen, error)
        }
        guard let read = Formats.importer(for: url)?.read else {
            return super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
        }
        do {
            let imported = try read(Data(contentsOf: url))
            let name = url.deletingPathExtension().lastPathComponent
            if !imported.leftOut.isEmpty, !ImportScreen.confirm(imported.leftOut, fileName: url.lastPathComponent) {
                return completionHandler(nil, false, CocoaError(.userCancelled))
            }
            let document = try create(imported.document, name: name, display: displayDocument)
            noteNewRecentDocumentURL(url)
            completionHandler(document, false, nil)
        } catch {
            completionHandler(nil, false, error)
        }
    }

    /// Opens a new, unsaved document with some content.
    @discardableResult
    func create(_ content: RichDocument, name: String, display: Bool = true) throws -> Document {
        guard let document = try makeUntitledDocument(ofType: DocumentFile.typeIdentifier) as? Document else { throw CocoaError(.fileReadUnknown) }
        document.load(content, name: name)
        addDocument(document)
        if display {
            document.makeWindowControllers()
            document.showWindows()
        }
        return document
    }
}
