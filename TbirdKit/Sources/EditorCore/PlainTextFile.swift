import Foundation

/// Plain text, with list markers typed out and table cells separated by tabs.
public enum PlainTextFile {
    public static let converter = DocumentConverter(
        title: "Plain Text",
        typeIdentifier: "public.plain-text",
        fileExtension: "txt",
        read: { data in
            var text: NSString?
            let encoding = NSString.stringEncoding(for: data, convertedString: &text, usedLossyConversion: nil)
            guard encoding != 0 || data.isEmpty else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            return ImportedDocument(RichDocument(text: text as String? ?? ""))
        },
        write: { Data(text(for: $0).utf8) }
    )

    static func text(for document: RichDocument) -> String {
        let paragraphs = document.paragraphs
        var lines = zip(paragraphs, RichDocument.listMarkers(for: paragraphs)).map { item, marker in
            marker.map { String(repeating: "    ", count: item.paragraph.format.indent) + $0.text + " " + item.paragraph.text } ?? item.paragraph.text
        }[...]
        return document.blocks.map { block in
            switch block {
            case .paragraph: lines.removeFirst()
            case .table(let table):
                table.rows.map { row in
                    row.map { cell in
                        defer { lines.removeFirst(cell.paragraphs.count) }
                        return lines.prefix(cell.paragraphs.count).joined(separator: " ")
                    }.joined(separator: "\t")
                }.joined(separator: "\n")
            }
        }.joined(separator: "\n")
    }
}
