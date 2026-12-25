import AppKit
import EditorCore
import EditorUI
import HTMLFormat
import MarkdownFormat
import UniformTypeIdentifiers
import WordFormat

/// The outside formats tbird can open or export. This is the only place that lists them.
@MainActor
enum Formats {
    /// Markdown is also a kind of plain text, so it has to come first.
    static let all: [DocumentConverter] = [
        WordFile.converter, DocumentPrinter.converter, MarkdownFile.converter, HTMLFile.converter,
        RichTextFile.converter, PlainTextFile.converter,
    ]
    /// Formats with their own copy and paste commands.
    static let clipboard: [DocumentConverter] = [MarkdownFile.converter]

    /// Formats that ordinary copy and paste understand, besides rich and plain text.
    static let pasted: [DocumentConverter] = [HTMLFile.converter]

    /// The format AI apps read and write documents in.
    static let assistant = MarkdownFile.converter

    /// The format to import a file with, or `nil` for tbird's own documents.
    static func importer(for url: URL) -> DocumentConverter? {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
        return all.first { format in
            guard format.read != nil, let supported = UTType(format.typeIdentifier) else { return false }
            return type?.conforms(to: supported) == true
        }
    }

    /// The format a menu item stands for.
    static func converter(for sender: Any?) -> DocumentConverter? {
        let identifier = (sender as? NSMenuItem)?.representedObject as? String
        return all.first { $0.typeIdentifier == identifier }
    }

    static func exportItems() -> [NSMenuItem] {
        all.filter { $0.write != nil }.map { item($0.title + "…", #selector(Document.exportCopy(_:)), $0) }
    }

    static func shareItems() -> [NSMenuItem] {
        [item("tbird Document…", #selector(Document.shareCopy(_:)), nil)]
            + all.filter { $0.write != nil }.map { item($0.title + "…", #selector(Document.shareCopy(_:)), $0) }
    }

    static func clipboardItems() -> [NSMenuItem] {
        clipboard.flatMap {
            [item("Copy as \($0.title)", #selector(Document.copyInFormat(_:)), $0), item("Paste from \($0.title)", #selector(Document.pasteFromFormat(_:)), $0)]
        }
    }

    private static func item(_ title: String, _ action: Selector, _ converter: DocumentConverter?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.representedObject = converter?.typeIdentifier
        return item
    }
}
