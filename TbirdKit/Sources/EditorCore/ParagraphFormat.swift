public enum NamedStyle: String, Codable, Hashable, Sendable, CaseIterable {
    case normal, title, subtitle, heading1, heading2, heading3, heading4, heading5, heading6

    public var title: String {
        switch self {
        case .normal: "Normal Text"
        case .title: "Title"
        case .subtitle: "Subtitle"
        default: "Heading \(headingLevel ?? 1)"
        }
    }

    /// 1 to 6 for headings, otherwise `nil`.
    public var headingLevel: Int? {
        switch self {
        case .heading1: 1
        case .heading2: 2
        case .heading3: 3
        case .heading4: 4
        case .heading5: 5
        case .heading6: 6
        case .normal, .title, .subtitle: nil
        }
    }

    /// The look this style gives text that has no formatting of its own.
    public var textFormat: TextFormat {
        var format = TextFormat()
        format.fontSize = switch self {
        case .normal: 14
        case .title: 30
        case .subtitle: 18
        case .heading1: 24
        case .heading2: 20
        case .heading3: 17
        case .heading4: 15
        case .heading5, .heading6: 14
        }
        format.bold = self == .title || (headingLevel ?? 0) > 0
        format.italic = self == .heading6
        if self == .subtitle { format.color = DocumentColor(red: 0.5, green: 0.5, blue: 0.5) }
        return format
    }

    /// Space before and after the paragraph, in points.
    public var spacing: (before: Double, after: Double) {
        switch self {
        case .normal: (0, 6)
        case .title: (0, 6)
        case .subtitle: (0, 14)
        case .heading1: (18, 6)
        case .heading2: (16, 6)
        case .heading3, .heading4, .heading5, .heading6: (12, 4)
        }
    }
}

public enum Alignment: String, Codable, Hashable, Sendable, CaseIterable {
    case left, center, right, justified
}

public enum ListKind: String, Codable, Hashable, Sendable, CaseIterable {
    case bulleted, numbered, checklist
}

public struct ListItem: Codable, Hashable, Sendable {
    public var kind: ListKind
    /// Whether a checklist item is finished.
    public var isChecked: Bool
    public var markerColor: DocumentColor?

    public init(_ kind: ListKind, isChecked: Bool = false, markerColor: DocumentColor? = nil) {
        self.kind = kind
        self.isChecked = isChecked
        self.markerColor = markerColor
    }
}

/// How a paragraph is laid out. A `nil` value means "use the named style's value".
public struct ParagraphFormat: Codable, Hashable, Sendable {
    public static let maximumIndent = 8
    public static let defaultLineSpacing = 1.15

    public var style: NamedStyle
    public var alignment: Alignment?
    /// A multiple of the normal line height.
    public var lineSpacing: Double?
    public var spaceBefore: Double?
    public var spaceAfter: Double?
    /// Indent level. For list items, this is also the nesting level.
    public var indent: Int
    public var list: ListItem?
    /// Lets links point to this paragraph. Set the first time something links here.
    public var anchor: String?

    public init(style: NamedStyle = .normal, indent: Int = 0, list: ListItem? = nil) {
        self.style = style
        self.indent = indent
        self.list = list
    }
}

public enum ParagraphChange: Hashable, Sendable {
    case style(NamedStyle)
    case alignment(Alignment?)
    case lineSpacing(Double?)
    case spaceBefore(Double?), spaceAfter(Double?)
    /// Moves the indent in or out by a number of levels.
    case indent(by: Int)
    case indentLevel(Int)
    /// `nil` takes the paragraph out of its list.
    case list(ListKind?)
    case checked(Bool)
    case markerColor(DocumentColor?)

    public func apply(to format: inout ParagraphFormat) {
        switch self {
        case .style(let style): format.style = style
        case .alignment(let value): format.alignment = value
        case .lineSpacing(let value): format.lineSpacing = value.map { min(max($0, 0.5), 10) }
        case .spaceBefore(let value): format.spaceBefore = value.map { min(max($0, 0), 500) }
        case .spaceAfter(let value): format.spaceAfter = value.map { min(max($0, 0), 500) }
        case .indent(let levels):
            format.indent = min(max(format.indent + levels, 0), ParagraphFormat.maximumIndent)
        case .indentLevel(let level): format.indent = min(max(level, 0), ParagraphFormat.maximumIndent)
        case .list(let kind):
            format.list = kind.map { ListItem($0, markerColor: format.list?.markerColor) }
        case .checked(let value): 
            if format.list?.kind == .checklist { format.list?.isChecked = value }
        case .markerColor(let value): format.list?.markerColor = value
        }
    }
}
