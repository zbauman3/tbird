import AppKit
import EditorCore
import UniformTypeIdentifiers
import WordFormat

/// The outside formats tbird can open or export. This is the only place that lists them.
enum Formats {
    static let all: [DocumentConverter] = [WordFile.converter]

    /// The format to import a file with, or `nil` for tbird's own documents.
    static func importer(for url: URL) -> DocumentConverter? {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
        return all.first { format in
            guard format.read != nil, let supported = UTType(format.typeIdentifier) else { return false }
            return type?.conforms(to: supported) == true
        }
    }

    @MainActor
    static func exportMenuItems() -> [NSMenuItem] {
        all.filter { $0.write != nil }.map {
            NSMenuItem(title: $0.title + "…", action: #selector(Document.exportCopy(_:)), keyEquivalent: "")
        }
    }
}
