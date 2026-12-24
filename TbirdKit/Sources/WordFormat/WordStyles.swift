import EditorCore
import Foundation

/// Paragraph settings as Word stores them.
struct WordLayout {
    var alignment: Alignment?
    var before: Double?, after: Double?
    var line: Double?, lineRule: String?
    var left = 0.0, firstLine = 0.0
    var listID: String?, listLevel = 0
    var ignoresSpacing = false, startsPage = false

    /// Adds direct settings on top of the ones already here.
    mutating func read(_ properties: Element?) {
        guard let properties else { return }
        switch properties["w:jc"]?.value {
        case "left", "start": alignment = .left
        case "center": alignment = .center
        case "right", "end": alignment = .right
        case "both", "distribute": alignment = .justified
        default: break
        }
        if let spacing = properties["w:spacing"]?.attributes {
            before = spacing["w:before"].flatMap(Double.init).map { $0 / twipsPerPoint } ?? before
            after = spacing["w:after"].flatMap(Double.init).map { $0 / twipsPerPoint } ?? after
            if let value = spacing["w:line"].flatMap(Double.init), value > 0 {
                line = value
                lineRule = spacing["w:lineRule"]
            }
        }
        if let list = properties["w:numPr"] {
            listID = list["w:numId"]?.value ?? listID
            listLevel = min(max(Int(list["w:ilvl"]?.value ?? "") ?? listLevel, 0), 8)
        }
        if let indent = properties["w:ind"]?.attributes {
            left = (indent["w:left"] ?? indent["w:start"]).flatMap(Double.init) ?? left
            firstLine = indent["w:firstLine"].flatMap(Double.init) ?? (indent["w:hanging"] == nil ? firstLine : 0)
        }
        if let value = properties["w:contextualSpacing"] { ignoresSpacing = WordStyles.isOn(value) }
        if let value = properties["w:pageBreakBefore"] { startsPage = WordStyles.isOn(value) }
    }

    /// Line spacing as a multiple of a normal line.
    func lineSpacing(fontSize: Double) -> Double? {
        guard let line else { return nil }
        if lineRule == nil || lineRule == "auto" { return line / 240 }
        let multiple = line / twipsPerPoint / (fontSize * 1.2)
        // "At least" only matters when it is taller than the text.
        return lineRule == "atLeast" ? max(multiple, 1) : multiple
    }
}

/// The styles a Word file defines, with everything inherited already filled in.
struct WordStyles {
    struct Style {
        var name = "normal"
        var named = NamedStyle.normal
        var text = TextFormat()
        var layout = WordLayout()
        var isInCapitals = false
        /// The definition of a table style, and its parts such as "firstRow".
        var table: Element?
        var conditions: [String: Element] = [:]
    }

    let defaultText: TextFormat
    private(set) var standard = Style()
    private var styles: [String: Style] = [:]
    private let themeFonts: [String: String]

    static func isOn(_ element: Element) -> Bool { !["0", "false", "off", "none"].contains(element.value) }

    init(_ root: Element?, theme: Element?) {
        let fonts = theme?.first("a:fontScheme")
        themeFonts = ["major": "a:majorFont", "minor": "a:minorFont"].compactMapValues {
            fonts?[$0]?["a:latin"]?.attributes["typeface"].flatMap { $0.isEmpty ? nil : $0 }
        }
        let defaults = root?["w:docDefaults"]
        defaultText = Self.text(defaults?["w:rPrDefault"]?["w:rPr"], themeFonts: themeFonts)
        var base = Style()
        base.layout.read(defaults?["w:pPrDefault"]?["w:pPr"])
        standard = base

        let definitions = root?.all("w:style") ?? []
        let byID = Dictionary(definitions.compactMap { item in item.attributes["w:styleId"].map { ($0, item) } }) { first, _ in first }
        var finished: [String: Style] = [:]
        func resolve(_ id: String, _ visited: Set<String> = []) -> Style {
            if let style = finished[id] { return style }
            guard let item = byID[id], !visited.contains(id), visited.count < 50 else { return base }
            var style = item["w:basedOn"]?.value.map { resolve($0, visited.union([id])) } ?? base
            style.name = (item["w:name"]?.value ?? id).lowercased()
            if let named = Self.namedStyle(style.name) { style.named = named }
            style.text = Self.text(item["w:rPr"], themeFonts: themeFonts).filled(from: style.text)
            style.layout.read(item["w:pPr"])
            if let capitals = item["w:rPr"]?["w:caps"] { style.isInCapitals = Self.isOn(capitals) }
            if item.attributes["w:type"] == "table" {
                if item["w:tblPr"]?["w:tblBorders"] != nil || style.table == nil { style.table = item }
                for part in item.all("w:tblStylePr") { part.attributes["w:type"].map { style.conditions[$0] = part } }
            }
            finished[id] = style
            return style
        }
        for id in byID.keys { _ = resolve(id) }
        styles = finished
        if let id = definitions.first(where: {
            $0.attributes["w:type"] == "paragraph" && ["1", "true"].contains($0.attributes["w:default"])
        })?.attributes["w:styleId"], let style = finished[id] { standard = style }
    }

    func style(_ id: String?) -> Style? { id.flatMap { styles[$0] } }

    private static func namedStyle(_ name: String) -> NamedStyle? {
        switch name {
        case "normal": .normal
        case "title": .title
        case "subtitle": .subtitle
        default:
            name.hasPrefix("heading ") ? Int(name.dropFirst(8)).flatMap { NamedStyle(rawValue: "heading\(min($0, 6))") } : nil
        }
    }

    // MARK: Text

    func text(_ properties: Element?) -> TextFormat { Self.text(properties, themeFonts: themeFonts) }

    private static func text(_ properties: Element?, themeFonts: [String: String]) -> TextFormat {
        var format = TextFormat()
        guard let properties else { return format }
        format.bold = properties["w:b"].map(isOn)
        format.italic = properties["w:i"].map(isOn)
        format.underline = properties["w:u"].map(isOn)
        format.strikethrough = (properties["w:strike"] ?? properties["w:dstrike"]).map(isOn)
        format.smallCaps = properties["w:smallCaps"].map(isOn)
        format.script = properties["w:vertAlign"].map {
            switch $0.value {
            case "superscript": .superscript
            case "subscript": .subscript
            default: .normal
            }
        }
        if let fonts = properties["w:rFonts"]?.attributes {
            let theme = (fonts["w:asciiTheme"] ?? fonts["w:hAnsiTheme"]).flatMap { themeFonts[String($0.prefix(5))] }
            format.fontName = theme ?? fonts["w:ascii"] ?? fonts["w:hAnsi"]
        }
        format.fontSize = properties["w:sz"]?.value.flatMap(Double.init).map { min(max($0 / 2, 1), 400) }
        format.letterSpacing = properties["w:spacing"]?.value.flatMap(Double.init).map { $0 / twipsPerPoint }
        // Black is what "automatic" looks like on paper. Keeping it would hide text in dark mode.
        format.color = DocumentColor(hex: properties["w:color"]?.value).flatMap { $0 == DocumentColor(red: 0, green: 0, blue: 0) ? nil : $0 }
        format.highlight = properties["w:highlight"]?.value.flatMap { highlights[$0] }.flatMap { DocumentColor(hex: $0) }
            ?? DocumentColor(hex: properties["w:shd"]?.attributes["w:fill"]).flatMap { $0 == DocumentColor(red: 1, green: 1, blue: 1) ? nil : $0 }
        return format
    }

    private static let highlights = [
        "yellow": "FFFF00", "green": "00FF00", "cyan": "00FFFF", "magenta": "FF00FF", "blue": "0000FF", "red": "FF0000",
        "darkBlue": "000080", "darkCyan": "008080", "darkGreen": "008000", "darkMagenta": "800080", "darkRed": "800000",
        "darkYellow": "808000", "darkGray": "808080", "lightGray": "C0C0C0", "black": "000000", "white": "FFFFFF",
    ]
}

/// The list formats a Word file defines.
struct WordLists {
    struct Level {
        let kind: ListKind
        let isChecked: Bool
        let properties: Element?
    }

    private var levels: [String: [Int: Element]] = [:]

    init(_ root: Element?) {
        func levels(in element: Element) -> [Int: Element] {
            Dictionary(element.all("w:lvl").compactMap { level in
                Int(level.attributes["w:ilvl"] ?? "").map { ($0, level) }
            }) { first, _ in first }
        }
        let shared = Dictionary((root?.all("w:abstractNum") ?? []).compactMap { item in
            item.attributes["w:abstractNumId"].map { ($0, levels(in: item)) }
        }) { first, _ in first }
        for list in root?.all("w:num") ?? [] {
            guard let id = list.attributes["w:numId"] else { continue }
            var found = list["w:abstractNumId"]?.value.flatMap { shared[$0] } ?? [:]
            for change in list.all("w:lvlOverride") { found.merge(levels(in: change)) { $1 } }
            self.levels[id] = found
        }
    }

    /// Returns `nil` when the paragraph is not really in a list.
    func level(_ level: Int, of id: String) -> Level? {
        guard id != "0", let list = levels[id] else { return nil }
        let found = list[level]
        let marker = found?["w:lvlText"]?.value ?? ""
        switch found?["w:numFmt"]?.value {
        case "none": return nil
        case "bullet":
            let isChecked = ["\u{2611}", "\u{2612}", "\u{2705}", "\u{2714}"].contains(marker)
            let isBox = isChecked || ["\u{2610}", "\u{25A1}", "\u{274F}", "\u{2751}"].contains(marker)
            return Level(kind: isBox ? .checklist : .bulleted, isChecked: isChecked, properties: found?["w:rPr"])
        default: return Level(kind: .numbered, isChecked: false, properties: found?["w:rPr"])
        }
    }
}
