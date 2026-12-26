import Foundation

/// Reads and writes `.tbird` files.
///
/// A file is JSON with a `version`. When the meaning of the file changes, raise `currentVersion`
/// and convert older versions while reading. Adding an optional value does not need a new version.
public enum DocumentFile {
    public static let typeIdentifier = "com.zbauman3.tbird.document"
    public static let currentVersion = 1

    public enum ReadError: LocalizedError, Equatable {
        case newerVersion
        case damaged

        public var errorDescription: String? {
            switch self {
            case .newerVersion: "This document was made with a newer version of tbird."
            case .damaged: "This document is damaged or is not a tbird document."
            }
        }

        public var recoverySuggestion: String? {
            switch self {
            case .newerVersion: "Update tbird, then open the document again."
            case .damaged: "If you have another copy of the document, try opening that."
            }
        }
    }

    private struct Contents: Codable {
        let version: Int
        let blocks: [Block]

        init(blocks: [Block]) {
            version = currentVersion
            self.blocks = blocks
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decode(Int.self, forKey: .version)
            // Before the rest, which can be different in a newer version.
            guard version <= currentVersion else { throw ReadError.newerVersion }
            guard version > 0 else { throw ReadError.damaged }
            blocks = try container.decode([Block].self, forKey: .blocks)
        }
    }

    public static func data(for document: RichDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Contents(blocks: document.blocks))
    }

    public static func document(from data: Data) throws -> RichDocument {
        do {
            return RichDocument(try JSONDecoder().decode(Contents.self, from: data).blocks)
        } catch {
            throw error as? ReadError ?? .damaged
        }
    }
}

extension Block: Codable {
    private enum Key: CodingKey {
        case paragraph, table
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        if container.contains(.table) {
            self = .table(try container.decode(Table.self, forKey: .table))
        } else {
            self = .paragraph(try container.decode(Paragraph.self, forKey: .paragraph))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .paragraph(let paragraph): try container.encode(paragraph, forKey: .paragraph)
        case .table(let table): try container.encode(table, forKey: .table)
        }
    }
}

// Reading goes through the normal initializers, so a file edited by hand cannot break the rules
// that the rest of the app relies on.

extension Paragraph {
    private enum Key: CodingKey {
        case runs, format
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        let runs = try container.decode([Run].self, forKey: .runs).map { run in
            Run(run.text.withoutLineBreaks, run.format.withinLimits)
        }
        var format = try container.decode(ParagraphFormat.self, forKey: .format)
        for change in [.indent(by: 0), .lineSpacing(format.lineSpacing), .spaceBefore(format.spaceBefore), .spaceAfter(format.spaceAfter)] as [ParagraphChange] {
            change.apply(to: &format)
        }
        self.init(runs, format: format)
    }
}

extension Cell {
    private enum Key: CodingKey {
        case paragraphs, format
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var format = try container.decode(CellFormat.self, forKey: .format)
        for change in [.borderWidth(format.borderWidth), .padding(format.padding)] as [CellFormatChange] { change.apply(to: &format) }
        self.init(try container.decode([Paragraph].self, forKey: .paragraphs), format: format)
    }
}

private extension TextFormat {
    var withinLimits: TextFormat {
        var result = self
        TextFormatChange.fontSize(fontSize).apply(to: &result)
        result.letterSpacing = letterSpacing.map { min(max($0, -100), 100) }
        return result
    }
}

extension Table {
    private enum Key: CodingKey {
        case rows, columnWidths, rowHeights
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        self.init(
            cells: try container.decode([[Cell]].self, forKey: .rows),
            columnWidths: try container.decode([Double].self, forKey: .columnWidths),
            rowHeights: try container.decode([Double].self, forKey: .rowHeights)
        )
    }
}
