import EditorCore
import MCPServer

/// Which part of a document a tool call is about. Reading and changing formatting describe it the same way.
extension DocumentTools {
    /// Kinds of paragraphs, by a name that the model can choose.
    enum Place: String, CaseIterable {
        case all, selection, headings, title, subtitle, heading1, heading2, heading3, heading4, heading5, heading6, normal, lists, tables

        func contains(_ item: LocatedParagraph) -> Bool {
            let format = item.paragraph.format
            return switch self {
            case .all, .selection: true
            case .headings: format.style.headingLevel != nil
            case .lists: format.list != nil
            case .tables: item.location.isInTable
            default: format.style.rawValue == rawValue
            }
        }
    }

    /// Finds the places that the arguments describe, or returns `nil` if they describe none.
    func places(_ arguments: [String: JSON], in session: EditorSession) throws -> [Range<Int>]? {
        let text = try value("text", arguments, \.string), kind = try choice("paragraphs", arguments, Place.self)
        let cells = try cellFilter(arguments, in: session.document)
        if text == nil, kind == nil, cells == nil { return nil }
        let place = kind ?? .all, document = session.document
        var places: [Range<Int>]
        if place == .selection {
            guard cells == nil else { throw Problem(message: "Use either selection, or table, row, and column.") }
            places = [session.selection.isEmpty ? session.selectedParagraphs[0].range : session.selection]
        } else {
            places = document.paragraphs.filter { place.contains($0) && cells?($0.location) != false }.map(\.range)
        }
        guard !places.isEmpty else { throw Problem(message: "The document has no such paragraphs: \(place.rawValue)\(cells == nil ? "" : " in these table cells").") }
        guard let text else { return places }
        let whole = document.length == 0 ? [] : document.matches(for: FindQuery(text, matchesCase: true))
        let found = place == .all && cells == nil ? whole : whole.filter { match in places.contains { $0.lowerBound <= match.lowerBound && $0.upperBound >= match.upperBound } }
        guard !found.isEmpty else { throw Problem(message: "This text is not there. Leave out marks such as ** and #, and copy the words exactly.") }
        return found
    }

    /// Where the tables are among the blocks of a document. The first one is table 1 for the model.
    func tables(in document: RichDocument) -> [Int] { document.blocks.indices.filter { document.table(at: $0) != nil } }

    /// Returns `nil` if the arguments do not mention cells. Rows and columns count from 1.
    private func cellFilter(_ arguments: [String: JSON], in document: RichDocument) throws -> ((ParagraphLocation) -> Bool)? {
        let number = try value("table", arguments, \.int), row = try value("row", arguments, \.int), column = try value("column", arguments, \.int)
        guard number != nil || row != nil || column != nil else { return nil }
        let tables = tables(in: document)
        guard !tables.isEmpty else { throw Problem(message: "The document has no tables.") }
        if let number, !tables.indices.contains(number - 1) { throw Problem(message: "There is no table \(number). The document has \(tables.count).") }
        let chosen = number.map { [tables[$0 - 1]] } ?? tables
        let sizes = chosen.compactMap(document.table(at:))
        guard sizes.contains(where: { table in row.map { 1...table.rows.count ~= $0 } != false && column.map { 1...table.columnCount ~= $0 } != false }) else {
            let list = sizes.map { "\($0.rows.count) rows and \($0.columnCount) columns" }.joined(separator: ", ")
            throw Problem(message: "There is no such cell. Table size: \(list).")
        }
        return { location in
            guard case .cell(let block, let itsRow, let itsColumn, _) = location, chosen.contains(block) else { return false }
            return (row ?? itsRow + 1) == itsRow + 1 && (column ?? itsColumn + 1) == itsColumn + 1
        }
    }

    nonisolated static let placeProperties: [String: JSON] = [
        "text": ["type": "string", "description": "Only this text. The words as the user sees them, without marks such as ** or #."],
        "paragraphs": .object([
            "type": "string", "enum": options(Place.self),
            "description": "Only these paragraphs, or only text in them. all is the whole document, and selection is what the user selected.",
        ]),
        "table": ["type": "integer", "minimum": 1, "description": "Only this table. 1 is the first one in the document."],
        "row": ["type": "integer", "minimum": 1, "description": "Only this table row. 1 is the first one. Without table, it applies to every table."],
        "column": ["type": "integer", "minimum": 1, "description": "Only this table column. 1 is the first one. Without table, it applies to every table."],
    ]

    nonisolated static func options<Choice: RawRepresentable & CaseIterable>(_: Choice.Type) -> JSON where Choice.RawValue == String {
        .array(Choice.allCases.map { .string($0.rawValue) })
    }
}
