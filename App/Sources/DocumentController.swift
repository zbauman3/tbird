import AppKit
import EditorCore

/// Opens files in other formats as new, untitled documents, so the original is never changed.
final class DocumentController: NSDocumentController {
    override func openDocument(
        withContentsOf url: URL, display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
    ) {
        guard let read = Formats.importer(for: url)?.read else {
            return super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
        }
        do {
            let imported = try read(Data(contentsOf: url))
            let name = url.deletingPathExtension().lastPathComponent
            if !imported.leftOut.isEmpty, !ImportScreen.confirm(imported.leftOut, fileName: url.lastPathComponent) {
                return completionHandler(nil, false, CocoaError(.userCancelled))
            }
            guard let document = try makeUntitledDocument(ofType: DocumentFile.typeIdentifier) as? Document else {
                return completionHandler(nil, false, CocoaError(.fileReadUnknown))
            }
            document.load(imported.document, name: name)
            addDocument(document)
            if displayDocument {
                document.makeWindowControllers()
                document.showWindows()
            }
            noteNewRecentDocumentURL(url)
            completionHandler(document, false, nil)
        } catch {
            completionHandler(nil, false, error)
        }
    }
}
