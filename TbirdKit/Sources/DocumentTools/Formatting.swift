import EditorCore
import Foundation
import MCPServer

/// `format_document`: looks that a text format such as Markdown has no way to write.
extension DocumentTools {
    /// Which paragraphs to format, by a name that the model can choose.
    private enum Place: String, CaseIterable {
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

    func format(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: true)
        if let unknown = arguments.keys.sorted().first(where: { Self.formatProperties[$0] == nil }) { throw Problem(message: "There is no property named \(unknown).") }
        let (text, paragraph) = try changes(arguments)
        guard !text.isEmpty || !paragraph.isEmpty else { throw Problem(message: "Say what to change, such as color or alignment.") }
        let ranges = try ranges(arguments, in: document.session)
        let commands = ranges.flatMap { range in
            // The style comes first, so that it does not get in the way of the rest.
            paragraph.map { EditorCommand.formatParagraphRange(range, $0) } + text.map { .formatRange(range, $0) }
        }
        guard perform(commands, in: document) else { return ToolResult("Nothing changed. The document already looks like this.") }
        return ToolResult("Formatted \(ranges.count) \(ranges.count == 1 ? "place" : "places") in \(Self.label(document)).")
    }

    private func ranges(_ arguments: [String: JSON], in session: EditorSession) throws -> [Range<Int>] {
        let text = try value("text", arguments, \.string), document = session.document
        guard let place = try choice("paragraphs", arguments, Place.self) ?? (text == nil ? nil : .all) else {
            throw Problem(message: "Say where, with text or paragraphs. For the whole document, set paragraphs to all.")
        }
        var places = document.paragraphs.filter(place.contains).map(\.range)
        if place == .selection { places = [session.selection.isEmpty ? session.selectedParagraphs[0].range : session.selection] }
        guard !places.isEmpty else { throw Problem(message: "The document has no such paragraphs: \(place.rawValue).") }
        guard let text else { return places }
        let whole = document.length == 0 ? [] : document.matches(for: FindQuery(text, matchesCase: true))
        let found = place == .all ? whole : whole.filter { match in places.contains { $0.lowerBound <= match.lowerBound && $0.upperBound >= match.upperBound } }
        guard !found.isEmpty else { throw Problem(message: "This text is not there. Leave out marks such as ** and #, and copy the words exactly.") }
        guard try found.count == 1 || value("every_match", arguments, \.bool) == true else {
            throw Problem(message: "This text is there \(found.count) times. Add words around it so that it fits one place, or set every_match.")
        }
        return found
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
        if arguments["list"]?.string == "none" { paragraph.append(.list(nil)) }
        else if let list = try choice("list", arguments, ListKind.self) { paragraph.append(.list(list)) }
        return (text, paragraph)
    }

    // MARK: Values

    /// A wrong kind of value is an error. Leaving it out silently would look as if it had worked.
    private func value<Value>(_ name: String, _ arguments: [String: JSON], _ read: (JSON) -> Value?) throws -> Value? {
        guard let json = arguments[name], json != .null else { return nil }
        guard let value = read(json) else { throw Problem(message: "\(name) has the wrong kind of value.") }
        return value
    }

    private func choice<Choice: RawRepresentable & CaseIterable>(_ name: String, _ arguments: [String: JSON], _: Choice.Type) throws -> Choice? where Choice.RawValue == String {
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

    nonisolated static let formatProperties: [String: JSON] = [
        "document": ["type": "string", "description": "The id from list_documents."],
        "text": ["type": "string", "description": "Format only this text. The words as the user sees them, without marks such as ** or #. Paragraph properties change the whole paragraph around it."],
        "every_match": ["type": "boolean", "description": "Format every place that has the text. The default is false."],
        "paragraphs": .object([
            "type": "string", "enum": options(Place.self),
            "description": "Format these paragraphs, or look for the text only there. all is the whole document, and selection is what the user selected.",
        ]),
        "bold": ["type": "boolean"], "italic": ["type": "boolean"], "underline": ["type": "boolean"], "strikethrough": ["type": "boolean"], "small_caps": ["type": "boolean"],
        "script": .object(["type": "string", "enum": options(Script.self)]),
        "font": ["type": "string", "description": "The name of a font family, such as Georgia, or default."],
        "font_size": ["type": "number", "minimum": 1, "maximum": 400, "description": "In points. Normal text has 14."],
        "color": ["type": "string", "description": "The text color: a name such as blue, a value such as #1E8E3E, or none for the usual one. Names look good in light and dark mode."],
        "highlight": ["type": "string", "description": "The color behind the text: a name such as yellow, a value such as #FFEE80, or none."],
        "clear_formatting": ["type": "boolean", "description": "First remove everything that was set on the text itself, except links."],
        "style": .object(["type": "string", "enum": options(NamedStyle.self), "description": "The kind of paragraph."]),
        "alignment": .object(["type": "string", "enum": options(Alignment.self)]),
        "line_spacing": ["type": "number", "minimum": 0.5, "maximum": 10, "description": "A multiple of the normal line height. The usual value is 1.15."],
        "space_before": ["type": "number", "minimum": 0, "description": "Space above the paragraph, in points."],
        "space_after": ["type": "number", "minimum": 0, "description": "Space below the paragraph, in points."],
        "list": .object(["type": "string", "enum": .array(["none"] + ListKind.allCases.map { .string($0.rawValue) })]),
    ]

    private nonisolated static func options<Choice: RawRepresentable & CaseIterable>(_: Choice.Type) -> JSON where Choice.RawValue == String {
        .array(Choice.allCases.map { .string($0.rawValue) })
    }
}
