/// Works out the marker in front of each list item.
public enum ListMarker: Hashable, Sendable {
    case bullet(level: Int)
    case number(Int, level: Int)
    case checkbox(isChecked: Bool)

    /// The marker as text, such as "•", "1.", or "b.".
    public var text: String {
        switch self {
        case .bullet(let level): ["•", "◦", "▪"][level % 3]
        case .checkbox(let isChecked): isChecked ? "☑" : "☐"
        case .number(let number, let level):
            switch level % 3 {
            case 0: "\(number)."
            case 1: Self.letters(number) + "."
            default: Self.roman(number) + "."
            }
        }
    }

    private static func letters(_ number: Int) -> String {
        var number = number, result = ""
        while number > 0 {
            number -= 1
            result = String(UnicodeScalar(UInt8(97 + number % 26))) + result
            number /= 26
        }
        return result
    }

    private static func roman(_ number: Int) -> String {
        let values = [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"),
                      (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")]
        var number = number, result = ""
        for (value, numeral) in values {
            while number >= value {
                result += numeral
                number -= value
            }
        }
        return result
    }
}

extension RichDocument {
    /// The list marker for each paragraph in `paragraphs`, or `nil` outside lists.
    ///
    /// Numbering starts again after a paragraph that is not in a list, and in each table cell.
    public static func listMarkers(for paragraphs: [LocatedParagraph]) -> [ListMarker?] {
        var counts: [Int: Int] = [:]
        var previous: ParagraphLocation?
        return paragraphs.map { item in
            defer { previous = item.location }
            if let previous, !continues(previous, item.location) { counts = [:] }
            let format = item.paragraph.format
            guard let list = format.list else {
                counts = [:]
                return nil
            }
            let level = format.indent
            counts = counts.filter { $0.key <= level }
            switch list.kind {
            case .bulleted:
                counts[level] = nil
                return .bullet(level: level)
            case .checklist:
                counts[level] = nil
                return .checkbox(isChecked: list.isChecked)
            case .numbered:
                counts[level, default: 0] += 1
                return .number(counts[level]!, level: level)
            }
        }
    }

    private static func continues(_ a: ParagraphLocation, _ b: ParagraphLocation) -> Bool {
        switch (a, b) {
        case (.body(let first), .body(let second)): second == first + 1
        case (.cell(let b1, let r1, let c1, _), .cell(let b2, let r2, let c2, _)): b1 == b2 && r1 == r2 && c1 == c2
        default: false
        }
    }
}
