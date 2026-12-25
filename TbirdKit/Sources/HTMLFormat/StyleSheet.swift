import EditorCore
import Foundation

/// The style rules of a page. It covers what pages made by word processors use: tags, classes, and
/// IDs, alone or inside each other. Rules with anything else are ignored.
struct StyleSheet {
    typealias Declarations = [String: String]

    private struct Selector {
        var tag: String?, id: String?, classes: [String] = []

        func matches(_ node: Node) -> Bool {
            (tag == nil || tag == node.name) && (id == nil || id == node.attributes["id"]) && classes.allSatisfy(node.classes.contains)
        }
    }

    private struct Rule {
        /// The element itself comes last, after the elements it has to be inside.
        let selectors: [Selector]
        let declarations: Declarations
        let weight: Int, order: Int
    }

    /// Rules by what the element needs to have, so that most rules never have to be checked.
    private var rules: [String: [Rule]] = [:]
    private var count = 0
    /// What "1rem" stands for, in points.
    private var rootSize = CSS.browserFontSize

    init(_ css: String) {
        var rest = Self.withoutComments(css)[...]
        while let brace = rest.firstIndex(of: "{") {
            var prelude = rest[..<brace]
            if let semicolon = prelude.lastIndex(of: ";") { prelude = prelude[prelude.index(after: semicolon)...] }
            var depth = 0
            let end = rest[brace...].firstIndex { character in
                if character == "{" { depth += 1 } else if character == "}" { depth -= 1 }
                return depth == 0
            } ?? rest.endIndex
            let body = rest[rest.index(after: brace)..<end]
            rest = end == rest.endIndex ? "" : rest[rest.index(after: end)...]
            // Rules that start with @ are for certain screens or for paper.
            if !prelude.contains("@") { add(prelude, Self.declarations(String(body))) }
        }
    }

    private mutating func add(_ prelude: Substring, _ declarations: Declarations) {
        for text in prelude.split(separator: ",") {
            let parts = text.replacingOccurrences(of: ">", with: " ").split(whereSeparator: \.isWhitespace).map(Self.selector)
            let selectors = parts.compactMap { $0 }
            guard selectors.count == parts.count, let last = selectors.last else { continue }
            let weight = selectors.reduce(0) { $0 + ($1.id == nil ? 0 : 10_000) + $1.classes.count * 100 + ($1.tag == nil ? 0 : 1) }
            let key = last.id.map { "#" + $0 } ?? last.classes.first.map { "." + $0 } ?? last.tag ?? "*"
            rules[key, default: []].append(Rule(selectors: selectors, declarations: declarations, weight: weight, order: count))
            count += 1
        }
    }

    private static func selector(_ text: Substring) -> Selector? {
        guard !text.contains(where: { ":[+~".contains($0) }) else { return nil }
        var result = Selector(), mark: Character?, name = ""
        func finish() {
            guard !name.isEmpty else { return }
            switch mark {
            case ".": result.classes.append(name)
            case "#": result.id = name
            default: if name != "*" { result.tag = name.lowercased() }
            }
            name = ""
        }
        for character in text {
            if character == "." || character == "#" {
                finish()
                mark = character
            } else {
                name.append(character)
            }
        }
        finish()
        return result
    }

    private static func withoutComments(_ css: String) -> String {
        css.replacingOccurrences(of: "/\\*[\\s\\S]*?\\*/|<!--|-->", with: "", options: .regularExpression)
    }

    /// Everything the page says about how an element looks, including its own `style`.
    func declarations(for node: Node) -> Declarations {
        matchingDeclarations(for: node).mapValues { value in
            // Nearly no value has a digit and an "m", and that is quick to find out.
            let mayFit = value.utf8.contains { $0 | 0x20 == UInt8(ascii: "m") } && value.utf8.contains { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
            return mayFit && value.localizedCaseInsensitiveContains("rem") ? resolvingRootSizes(value) : value
        }
    }

    /// The same, exactly as written.
    private func matchingDeclarations(for node: Node) -> Declarations {
        var found: [Rule] = []
        if !rules.isEmpty {
            let keys = [node.name, "*"] + node.classes.map { "." + $0 } + (node.attributes["id"].map { ["#" + $0] } ?? [])
            for key in Set(keys) { found += rules[key]?.filter { Self.matches($0.selectors, node) } ?? [] }
            found.sort { ($0.weight, $0.order) < ($1.weight, $1.order) }
        }
        var result = found.reduce(into: Declarations()) { $0.merge($1.declarations) { $1 } }
        if let style = node.attributes["style"] { result.merge(Self.declarations(style)) { $1 } }
        return result
    }

    private func resolvingRootSizes(_ value: String) -> String {
        value.replacing(/(\d*\.?\d+)rem\b/.ignoresCase()) { match in "\((Double(match.1) ?? 0) * rootSize)pt" }
    }

    /// Uses the size that a page states for its "rem" sizes. Copied text leaves it out, and then the
    /// usual size of browsers counts. Guessing better from the text would go wrong on other sites.
    mutating func findRootSize(in root: Node) {
        guard root.name == "html", let points = CSS.points(declarations(for: root)["font-size"], em: CSS.browserFontSize), points > 0
        else { return }
        rootSize = points
    }

    private static func matches(_ selectors: [Selector], _ node: Node) -> Bool {
        guard selectors.last?.matches(node) == true else { return false }
        var remaining = selectors.dropLast(), ancestor = node.parent
        while let wanted = remaining.last {
            guard let current = ancestor else { return false }
            if wanted.matches(current) { remaining.removeLast() }
            ancestor = current.parent
        }
        return true
    }

    /// Reads "name: value; name: value".
    static func declarations(_ text: String) -> Declarations {
        var result: Declarations = [:], name: String?, part = "", quote: Character?, depth = 0
        func finish() {
            let value = part.replacingOccurrences(of: "!important", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespacesAndNewlines)
            if let name, !value.isEmpty {
                result[name] = value
                // These short forms set the same things as the long ones, so the last one counts.
                if name == "background" { result["background-color"] = value }
                if name == "font" { result.merge(font(value)) { $1 } }
                for box in ["margin", "padding"] where name == box {
                    let sides = value.split(whereSeparator: \.isWhitespace).map(String.init)
                    result[box + "-top"] = sides[0]
                    result[box + "-bottom"] = sides.count > 2 ? sides[2] : sides[0]
                    result[box + "-left"] = sides.count > 3 ? sides[3] : sides.count > 1 ? sides[1] : sides[0]
                }
            }
            name = nil
            part = ""
        }
        for character in text {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth -= 1
            } else if character == ";", depth <= 0 {
                finish()
                continue
            } else if character == ":", name == nil {
                name = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                part = ""
                continue
            }
            part.append(character)
        }
        finish()
        return result
    }
}

extension StyleSheet {
    /// The parts of the short form "italic bold 12px/1.5 Helvetica, Arial", which apps such as TextEdit write.
    private static func font(_ value: String) -> Declarations {
        let words = value.split(separator: " ")
        // The size comes before the names. Weights look like sizes, but have no unit.
        guard let index = words.firstIndex(where: { $0.first?.isNumber == true && Double($0) == nil || $0.hasSuffix("large") || $0.hasSuffix("small") || $0 == "medium" }),
              index + 1 < words.count else { return [:] }
        let size = words[index].split(separator: "/", maxSplits: 1).map(String.init)
        var result = ["font-size": size[0], "font-family": words[(index + 1)...].joined(separator: " "), "font-weight": "normal", "font-style": "normal"]
        if size.count > 1 { result["line-height"] = size[1] }
        for word in words[..<index] {
            if word == "italic" || word == "oblique" { result["font-style"] = String(word) }
            if word.hasPrefix("bold") || word == "lighter" || Double(word) != nil { result["font-weight"] = String(word) }
            if word == "small-caps" { result["font-variant"] = String(word) }
        }
        return result
    }
}

/// Values in style rules.
enum CSS {
    /// What browsers use when a page does not say: 16 pixels, in points.
    static let browserFontSize = 12.0

    /// A length in points. `em` is the current font size.
    static func points(_ text: String?, em: Double) -> Double? {
        guard let text = text?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        let digits = text.prefix { $0.isASCII && ($0.isNumber || "+-.".contains($0)) }
        guard let number = Double(inFile: digits) else { return nil }
        switch text.dropFirst(digits.count) {
        case "pt": return number
        case "px": return number * 0.75
        case "": return number == 0 ? 0 : nil
        case "em": return number * em
        case "rem": return number * browserFontSize
        case "%": return number / 100 * em
        case "in": return number * 72
        case "cm": return number * 72 / 2.54
        case "mm": return number * 72 / 25.4
        default: return nil
        }
    }

    static func fontSize(_ text: String, parent: Double) -> Double? {
        let normal = NamedStyle.normal.textFormat.fontSize!
        let scale: Double? = switch text.lowercased() {
        case "xx-small": 0.6
        case "x-small": 0.75
        case "small": 0.89
        case "medium": 1
        case "large": 1.2
        case "x-large": 1.5
        case "xx-large": 2
        case "xxx-large": 3
        default: nil
        }
        if let scale { return normal * scale }
        switch text.lowercased() {
        case "smaller": return parent / 1.2
        case "larger": return parent * 1.2
        default: return points(text, em: parent).flatMap { $0 > 0 ? $0 : nil }
        }
    }

    /// Returns `nil` for "transparent", "inherit", and colors it does not know.
    static func color(_ text: String?) -> DocumentColor? {
        guard let text = text?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasPrefix("#") {
            var digits = String(text.dropFirst())
            if digits.count == 3 || digits.count == 4 { digits = digits.map { "\($0)\($0)" }.joined() }
            guard digits.count == 6 || digits.count == 8 && !digits.hasSuffix("00") else { return nil }
            return DocumentColor(hex: digits.prefix(6))
        }
        if text.hasPrefix("rgb"), let open = text.firstIndex(of: "("), let close = text.firstIndex(of: ")") {
            let parts = text[text.index(after: open)..<close].split { $0 == "," || $0 == "/" || $0.isWhitespace }
            let values = parts.enumerated().compactMap { index, part -> Double? in
                if part.hasSuffix("%") { return Double(inFile: part.dropLast()).map { $0 / 100 } }
                return Double(inFile: part).map { index < 3 ? $0 / 255 : $0 }
            }
            guard values.count == parts.count, values.count >= 3 else { return nil }
            let alpha = min(max(values.count > 3 ? values[3] : 1, 0), 1)
            guard alpha > 0.02 else { return nil }
            // See-through colors look the way they would on white paper.
            let mixed = values.prefix(3).map { min(max($0, 0), 1) * alpha + 1 - alpha }
            return DocumentColor(red: mixed[0], green: mixed[1], blue: mixed[2])
        }
        return names[text].flatMap { color("#" + $0) }
    }

    private static let names = [
        "black": "000000", "white": "ffffff", "red": "ff0000", "green": "008000", "blue": "0000ff", "yellow": "ffff00",
        "orange": "ffa500", "purple": "800080", "pink": "ffc0cb", "brown": "a52a2a", "gray": "808080", "grey": "808080",
        "silver": "c0c0c0", "maroon": "800000", "olive": "808000", "lime": "00ff00", "aqua": "00ffff", "cyan": "00ffff",
        "teal": "008080", "navy": "000080", "fuchsia": "ff00ff", "magenta": "ff00ff", "gold": "ffd700", "crimson": "dc143c",
        "tomato": "ff6347", "coral": "ff7f50", "indigo": "4b0082", "violet": "ee82ee", "turquoise": "40e0d0", "tan": "d2b48c",
        "darkred": "8b0000", "darkgreen": "006400", "darkblue": "00008b", "darkorange": "ff8c00", "darkgray": "a9a9a9",
        "darkgrey": "a9a9a9", "dimgray": "696969", "dimgrey": "696969", "lightgray": "d3d3d3", "lightgrey": "d3d3d3",
        "lightblue": "add8e6", "lightgreen": "90ee90", "lightyellow": "ffffe0", "steelblue": "4682b4", "royalblue": "4169e1",
        "whitesmoke": "f5f5f5",
    ]

    /// The first font in the list that is on this Mac. System fonts have no name in tbird.
    static func font(_ list: String, installed: Set<String>) -> String? {
        let names = list.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \n\t")) }.filter { !$0.isEmpty }
        for name in names {
            if systemFonts.contains(name.lowercased()) || name.hasPrefix(".") { return nil }
            if installed.contains(name.lowercased()) { return name }
        }
        return names.first
    }

    private static let systemFonts: Set<String> = [
        "-apple-system", "blinkmacsystemfont", "system-ui", "ui-sans-serif", "sans-serif", "serif", "inherit", "initial", "unset",
        "system font", "ui-serif", "ui-rounded", "monospace", "ui-monospace", "cursive", "fantasy",
    ]

    struct Border {
        var width: Double?
        var color: DocumentColor?
    }

    static func border(_ declarations: StyleSheet.Declarations, em: Double) -> Border? {
        for name in ["border", "border-top", "border-bottom", "border-left", "border-right"] {
            guard let value = declarations[name]?.lowercased() else { continue }
            // Spaces inside a color such as "rgb(0, 0, 0)" do not separate values.
            let parts = value.replacingOccurrences(of: ",\\s+", with: ",", options: .regularExpression).split(separator: " ").map(String.init)
            var border = Border()
            for part in parts {
                switch part {
                case "none", "hidden": return Border(width: 0)
                case "thin": border.width = 1
                case "medium": border.width = 2
                case "thick": border.width = 4
                default:
                    if let width = points(part, em: em) { border.width = width } else if let color = color(part) { border.color = color }
                }
            }
            return border
        }
        return nil
    }
}
