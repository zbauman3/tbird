import EditorCore
import Foundation
import MCPServer

/// `read_formatting`: describes looks with the same names and values that `format_document` takes.
extension DocumentTools {
    /// More would fill the model's memory with looks that are mostly the same.
    static let paragraphLimit = 100

    func readFormatting(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: false), content = document.session.document
        try refuseUnknown(arguments, besides: Self.readFormattingProperties)
        let places = try places(arguments, in: document.session) ?? content.paragraphs.map(\.range)
        let all = content.paragraphs(touching: places)
        let skipped = try max(value("skip", arguments, \.int) ?? 0, 0)
        guard skipped < all.count else { throw Problem(message: "There are only \(all.count) paragraphs.") }
        let part = all.dropFirst(skipped).prefix(Self.paragraphLimit), tables = tables(in: content)
        let lines = part.map { item, place in String(decoding: describe(item, in: place, of: content, tables: tables).data, as: UTF8.self) }
        let last = skipped + part.count
        let rest = last < all.count ? " Paragraphs \(skipped + 1) to \(last) of \(all.count). For more, set skip to \(last)." : ""
        return ToolResult("Formatting in \(Self.label(document)), one paragraph per line. What is missing has its usual value.\(rest)", lines.joined(separator: "\n"))
    }

    private func describe(_ item: LocatedParagraph, in place: Range<Int>, of document: RichDocument, tables: [Int]) -> JSON {
        let format = item.paragraph.format
        var result: [String: JSON] = ["style": .string(format.style.rawValue)]
        result["alignment"] = format.alignment.map { .string($0.rawValue) }
        result["line_spacing"] = format.lineSpacing.map { .number($0) }
        result["space_before"] = format.spaceBefore.map { .number($0) }
        result["space_after"] = format.spaceAfter.map { .number($0) }
        if format.indent != 0 { result["indent"] = .number(Double(format.indent)) }
        result["list"] = format.list.map { .string($0.kind.rawValue) }
        result["marker_color"] = format.list?.markerColor.map(Self.hex)
        if case .cell(let block, let row, let column, _) = item.location, let table = document.table(at: block) {
            result["table"] = tables.firstIndex(of: block).map { .number(Double($0 + 1)) }
            result["row"] = .number(Double(row + 1))
            result["column"] = .number(Double(column + 1))
            let cell = table.rows[row][column].format, usual = CellFormat()
            result["cell_color"] = cell.background.map(Self.hex)
            result["border_color"] = cell.borderColor.map(Self.hex)
            if cell.borderWidth != usual.borderWidth { result["border_width"] = .number(cell.borderWidth) }
            if cell.padding != usual.padding { result["cell_padding"] = .number(cell.padding) }
            if cell.verticalAlignment != usual.verticalAlignment { result["vertical_alignment"] = .string(cell.verticalAlignment.rawValue) }
        }
        let local = max(place.lowerBound - item.start, 0)..<max(min(place.upperBound, item.end) - item.start, 0)
        let runs = local.isEmpty ? [] : item.paragraph.runs(in: local)
        result["parts"] = .array(runs.map { describe($0, style: format.style.textFormat) })
        return .object(result)
    }

    /// Says how the text looks, wherever that comes from. So the look can be given to text with another style.
    private func describe(_ run: Run, style: TextFormat) -> JSON {
        let format = run.format.filled(from: style)
        var result: [String: JSON] = ["text": .string(run.text.count > 60 ? run.text.prefix(60) + "…" : run.text)]
        for (name, value) in [("bold", \TextFormat.bold), ("italic", \.italic), ("underline", \.underline), ("strikethrough", \.strikethrough), ("small_caps", \.smallCaps)] {
            // "Off" is only worth saying where the style has it on.
            if format[keyPath: value] == true || style[keyPath: value] == true { result[name] = .bool(format[keyPath: value] == true) }
        }
        if let script = format.script, script != .normal { result["script"] = .string(script.rawValue) }
        result["font"] = format.fontName.map { .string($0) }
        result["font_size"] = format.fontSize.map { .number($0) }
        result["font_weight"] = format.fontWeight.map { .string($0.rawValue) }
        result["letter_spacing"] = format.letterSpacing.map { .number($0) }
        result["color"] = format.color.map(Self.hex)
        result["highlight"] = format.highlight.map(Self.hex)
        return .object(result)
    }

    private static func hex(_ color: DocumentColor) -> JSON { .string("#" + color.hex) }

    nonisolated static let readFormattingProperties: [String: JSON] = placeProperties.merging([
        "document": ["type": "string", "description": "The id from list_documents. Without it, the document in front."],
        "skip": ["type": "integer", "minimum": 0, "description": "How many paragraphs to leave out at the start. An answer has at most 100."],
    ]) { $1 }
}
