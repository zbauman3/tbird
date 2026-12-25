import EditorCore
import Foundation
import MCPServer

/// `format_document`: looks that a text format such as Markdown has no way to write.
extension DocumentTools {
    func format(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: true), session = document.session
        try refuseUnknown(arguments, besides: Self.formatProperties)
        let (text, paragraph) = try changes(arguments), cell = try cellChanges(arguments)
        guard !text.isEmpty || !paragraph.isEmpty || !cell.isEmpty else { throw Problem(message: "Say what to change, such as color or alignment.") }
        guard let places = try places(arguments, in: session) else {
            throw Problem(message: "Say where, with text, paragraphs, table, row, or column. For the whole document, set paragraphs to all.")
        }
        guard try arguments["text"]?.string == nil || places.count == 1 || value("every_match", arguments, \.bool) == true else {
            throw Problem(message: "This text is there \(places.count) times. Add words around it so that it fits one place, or set every_match.")
        }
        // A selection of cells is a rectangle, which one range of text cannot describe.
        let selectsCells = arguments["paragraphs"]?.string == Place.selection.rawValue && arguments["text"]?.string == nil
        let touched = session.document.paragraphs(touching: places)
        guard cell.isEmpty || (selectsCells ? session.selectedCells != nil : touched.contains { $0.item.location.isInTable }) else {
            throw Problem(message: "This place is not in a table, so it has no cells to change.")
        }
        // The style comes first, so that it does not get in the way of the rest.
        var changes = paragraph.map(FormatChange.paragraph) + text.map(FormatChange.text)
        if !selectsCells { changes += cell.map(FormatChange.cell) }
        let commands = [.formatPlaces(places, changes)] + (selectsCells ? cell.map { EditorCommand.formatCells($0) } : [])
        guard perform(commands, in: document) else { return ToolResult("Nothing changed. The document already looks like this.") }
        return ToolResult("Formatted \(places.count) \(places.count == 1 ? "place" : "places") in \(Self.label(document)).")
    }

    func refuseUnknown(_ arguments: [String: JSON], besides known: [String: JSON]) throws {
        if let unknown = arguments.keys.sorted().first(where: { known[$0] == nil }) { throw Problem(message: "There is no property named \(unknown).") }
    }

    private func cellChanges(_ arguments: [String: JSON]) throws -> [CellFormatChange] {
        var cell: [CellFormatChange] = []
        if let color = try color("cell_color", arguments, NamedColor.highlight) { cell.append(.background(color.value)) }
        if let color = try color("border_color", arguments, NamedColor.text) { cell.append(.borderColor(color.value)) }
        if let width = try value("border_width", arguments, \.double) { cell.append(.borderWidth(width)) }
        if let padding = try value("cell_padding", arguments, \.double) { cell.append(.padding(padding)) }
        if let alignment = try choice("vertical_alignment", arguments, VerticalAlignment.self) { cell.append(.verticalAlignment(alignment)) }
        return cell
    }

    private func changes(_ arguments: [String: JSON]) throws -> (text: [TextFormatChange], paragraph: [ParagraphChange]) {
        var text: [TextFormatChange] = [], paragraph: [ParagraphChange] = []
        if try value("clear_formatting", arguments, \.bool) == true { text.append(.clear) }
        if let isOn = try value("bold", arguments, \.bool) { text.append(.bold(isOn)) }
        if let isOn = try value("italic", arguments, \.bool) { text.append(.italic(isOn)) }
        if let isOn = try value("underline", arguments, \.bool) { text.append(.underline(isOn)) }
        if let isOn = try value("strikethrough", arguments, \.bool) { text.append(.strikethrough(isOn)) }
        if let isOn = try value("small_caps", arguments, \.bool) { text.append(.smallCaps(isOn)) }
        if let script = try choice("script", arguments, Script.self) { text.append(.script(script)) }
        if let size = try value("font_size", arguments, \.double) { text.append(.fontSize(size)) }
        if let weight = try choice("font_weight", arguments, FontWeight.self) { text.append(.fontWeight(weight)) }
        if let spacing = try value("letter_spacing", arguments, \.double) { text.append(.letterSpacing(spacing)) }
        if let name = try value("font", arguments, \.string) {
            let family = name == "default" ? nil : library?.fontFamily(named: name)
            guard family != nil || name == "default" else { throw Problem(message: "The font \(name) is not on this Mac.") }
            text.append(.fontName(family))
        }
        if let color = try color("color", arguments, NamedColor.text) { text.append(.color(color.value)) }
        if let color = try color("highlight", arguments, NamedColor.highlight) { text.append(.highlight(color.value)) }

        if let style = try choice("style", arguments, NamedStyle.self) { paragraph.append(.style(style)) }
        if let alignment = try choice("alignment", arguments, Alignment.self) { paragraph.append(.alignment(alignment)) }
        if let spacing = try value("line_spacing", arguments, \.double) { paragraph.append(.lineSpacing(spacing)) }
        if let space = try value("space_before", arguments, \.double) { paragraph.append(.spaceBefore(space)) }
        if let space = try value("space_after", arguments, \.double) { paragraph.append(.spaceAfter(space)) }
        if let level = try value("indent", arguments, \.int) { paragraph.append(.indentLevel(level)) }
        if arguments["list"]?.string == "none" { paragraph.append(.list(nil)) }
        else if let list = try choice("list", arguments, ListKind.self) { paragraph.append(.list(list)) }
        if let color = try color("marker_color", arguments, NamedColor.text) { paragraph.append(.markerColor(color.value)) }
        return (text, paragraph)
    }

    // MARK: Values

    /// A wrong kind of value is an error. Leaving it out silently would look as if it had worked.
    func value<Value>(_ name: String, _ arguments: [String: JSON], _ read: (JSON) -> Value?) throws -> Value? {
        guard let json = arguments[name], json != .null else { return nil }
        guard let value = read(json) else { throw Problem(message: "\(name) has the wrong kind of value.") }
        return value
    }

    func choice<Choice: RawRepresentable & CaseIterable>(_ name: String, _ arguments: [String: JSON], _: Choice.Type) throws -> Choice? where Choice.RawValue == String {
        guard let text = try value(name, arguments, \.string) else { return nil }
        guard let choice = Choice(rawValue: text) else {
            throw Problem(message: "\(name) can be \(Choice.allCases.map(\.rawValue).joined(separator: ", ")), but not \(text).")
        }
        return choice
    }

    /// `value` is `nil` for the usual color.
    private func color(_ name: String, _ arguments: [String: JSON], _ names: [NamedColor]) throws -> (value: DocumentColor?, Void)? {
        guard let text = try value(name, arguments, \.string) else { return nil }
        if text == "none" { return (nil, ()) }
        if let named = names.first(where: { $0.name.lowercased() == text.lowercased() }) { return (named.color, ()) }
        guard text.hasPrefix("#"), let color = DocumentColor(hex: text.dropFirst()) else {
            throw Problem(message: "\(name) can be like #1E8E3E, none, or \(names.map { $0.name.lowercased() }.joined(separator: ", ")), but not \(text).")
        }
        return (color, ())
    }

    // MARK: Definition

    nonisolated static let formatProperties: [String: JSON] = placeProperties.merging([
        "document": ["type": "string", "description": "The id from list_documents."],
        "every_match": ["type": "boolean", "description": "Format every place that has the text. The default is false."],
        "bold": ["type": "boolean"], "italic": ["type": "boolean"], "underline": ["type": "boolean"], "strikethrough": ["type": "boolean"], "small_caps": ["type": "boolean"],
        "script": .object(["type": "string", "enum": options(Script.self)]),
        "font": ["type": "string", "description": "The name of a font family, such as Georgia, or default."],
        "font_size": ["type": "number", "minimum": 1, "maximum": 400, "description": "In points. Normal text has 14."],
        "font_weight": .object(["type": "string", "enum": options(FontWeight.self), "description": "The weight of text that is not bold."]),
        "letter_spacing": ["type": "number", "description": "Extra space between letters, in points. The usual value is 0."],
        "color": ["type": "string", "description": "The text color: a name such as blue, a value such as #1E8E3E, or none for the usual one. Names look good in light and dark mode."],
        "highlight": ["type": "string", "description": "The color behind the text: a name such as yellow, a value such as #FFEE80, or none."],
        "clear_formatting": ["type": "boolean", "description": "First remove everything that was set on the text itself, except links."],
        "style": .object(["type": "string", "enum": options(NamedStyle.self), "description": "The kind of paragraph. Like all paragraph properties, it applies to the whole paragraph around a text."]),
        "alignment": .object(["type": "string", "enum": options(Alignment.self)]),
        "line_spacing": ["type": "number", "minimum": 0.5, "maximum": 10, "description": "A multiple of the normal line height. The usual value is 1.15."],
        "space_before": ["type": "number", "minimum": 0, "description": "Space above the paragraph, in points."],
        "space_after": ["type": "number", "minimum": 0, "description": "Space below the paragraph, in points."],
        "indent": ["type": "integer", "minimum": 0, "maximum": 8, "description": "The indent level. 0 is the usual one. In lists, it is the nesting level."],
        "list": .object(["type": "string", "enum": .array(["none"] + ListKind.allCases.map { .string($0.rawValue) })]),
        "marker_color": ["type": "string", "description": "The color of the bullets or numbers of a list, written like color."],
        "cell_color": ["type": "string", "description": "The background of table cells, written like highlight."],
        "border_color": ["type": "string", "description": "The border of table cells, written like color."],
        "border_width": ["type": "number", "minimum": 0, "maximum": 20, "description": "The border of table cells, in points. The usual value is 1."],
        "cell_padding": ["type": "number", "minimum": 0, "maximum": 72, "description": "Space between the border of a table cell and its text, in points. The usual value is 6."],
        "vertical_alignment": .object(["type": "string", "enum": options(VerticalAlignment.self), "description": "Where text sits in table cells. The usual value is top."]),
    ]) { $1 }
}
