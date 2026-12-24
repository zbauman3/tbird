/// A color in the sRGB color space, with components from 0 to 1.
public struct DocumentColor: Codable, Hashable, Sendable {
    public var red, green, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public enum Script: String, Codable, Hashable, Sendable, CaseIterable {
    case normal, superscript, `subscript`
}

/// How a stretch of text looks. A `nil` value means "use the paragraph style's value".
public struct TextFormat: Codable, Hashable, Sendable {
    public var bold: Bool?
    public var italic: Bool?
    public var underline: Bool?
    public var strikethrough: Bool?
    public var smallCaps: Bool?
    public var script: Script?
    /// A font family name.
    public var fontName: String?
    public var fontSize: Double?
    public var color: DocumentColor?
    public var highlight: DocumentColor?
    /// Extra space between letters, in points.
    public var letterSpacing: Double?
    public var link: String?

    public init() {}

    /// Returns this format with every missing value taken from `base`.
    public func filled(from base: TextFormat) -> TextFormat {
        var result = self
        result.bold = bold ?? base.bold
        result.italic = italic ?? base.italic
        result.underline = underline ?? base.underline
        result.strikethrough = strikethrough ?? base.strikethrough
        result.smallCaps = smallCaps ?? base.smallCaps
        result.script = script ?? base.script
        result.fontName = fontName ?? base.fontName
        result.fontSize = fontSize ?? base.fontSize
        result.color = color ?? base.color
        result.highlight = highlight ?? base.highlight
        result.letterSpacing = letterSpacing ?? base.letterSpacing
        result.link = link ?? base.link
        return result
    }
}

/// One change to a text format. `nil` returns to the paragraph style's value.
public enum TextFormatChange: Hashable, Sendable {
    case bold(Bool?), italic(Bool?), underline(Bool?), strikethrough(Bool?), smallCaps(Bool?)
    case script(Script?)
    case fontName(String?), fontSize(Double?)
    case color(DocumentColor?), highlight(DocumentColor?)
    case letterSpacing(Double?)
    case link(String?)
    /// Removes everything except links.
    case clear

    public func apply(to format: inout TextFormat) {
        switch self {
        case .bold(let value): format.bold = value
        case .italic(let value): format.italic = value
        case .underline(let value): format.underline = value
        case .strikethrough(let value): format.strikethrough = value
        case .smallCaps(let value): format.smallCaps = value
        case .script(let value): format.script = value
        case .fontName(let value): format.fontName = value
        case .fontSize(let value): format.fontSize = value.map { min(max($0, 1), 400) }
        case .color(let value): format.color = value
        case .highlight(let value): format.highlight = value
        case .letterSpacing(let value): format.letterSpacing = value
        case .link(let value): format.link = value
        case .clear:
            let link = format.link
            format = TextFormat()
            format.link = link
        }
    }
}

/// A text style that is either on or off.
public enum TextToggle: String, Hashable, Sendable, CaseIterable {
    case bold, italic, underline, strikethrough, smallCaps, superscript, `subscript`

    public func isOn(in format: TextFormat) -> Bool {
        switch self {
        case .bold: format.bold ?? false
        case .italic: format.italic ?? false
        case .underline: format.underline ?? false
        case .strikethrough: format.strikethrough ?? false
        case .smallCaps: format.smallCaps ?? false
        case .superscript: format.script == .superscript
        case .subscript: format.script == .subscript
        }
    }

    func change(to isOn: Bool) -> TextFormatChange {
        switch self {
        case .bold: .bold(isOn)
        case .italic: .italic(isOn)
        case .underline: .underline(isOn)
        case .strikethrough: .strikethrough(isOn)
        case .smallCaps: .smallCaps(isOn)
        case .superscript: .script(isOn ? .superscript : .normal)
        case .subscript: .script(isOn ? .subscript : .normal)
        }
    }
}
