import EditorCore
import Foundation

/// Writes the parts of a document that Markdown can hold: headings, lists, tables, links, and
/// bold, italic, and strikethrough text.
enum MarkdownWriter {
    static func text(for document: RichDocument) -> String {
        let markers = RichDocument.listMarkers(for: document.paragraphs)
        var result = "", next = 0, wasInList = false
        /// How far the text of the current item at each level is indented.
        var widths: [Int: Int] = [:]
        for block in document.blocks {
            var piece = "", isInList = false
            switch block {
            case .paragraph(let paragraph):
                let marker = markers[next]
                next += 1
                // White space at the start would turn a paragraph into code.
                piece = String(text(paragraph.runs, isBold: paragraph.format.style.textFormat.bold == true).drop(while: \.isWhitespace))
                let isEmpty = piece.isEmpty
                if !isEmpty, let level = paragraph.format.style == .title ? 1 : paragraph.format.style.headingLevel {
                    piece = String(repeating: "#", count: level) + " " + escapedEnd(piece)
                } else {
                    piece = escapedStart(piece)
                }
                if let marker {
                    isInList = true
                    if !wasInList { widths = [:] }
                    let level = paragraph.format.indent
                    let symbol = switch marker {
                    case .bullet: "- "
                    case .number(let number, _): "\(number). "
                    case .checkbox(let isChecked): isChecked ? "- [x] " : "- [ ] "
                    }
                    widths = widths.filter { $0.key < level }
                    let indent = widths.values.reduce(0, +)
                    if case .number = marker { widths[level] = symbol.count } else { widths[level] = 2 }
                    piece = String(repeating: " ", count: indent) + symbol + piece
                } else if isEmpty {
                    // Markdown has no empty paragraphs.
                    wasInList = false
                    continue
                }
            case .table(let table):
                next += table.rows.joined().reduce(0) { $0 + $1.paragraphs.count }
                piece = text(table)
            }
            if !result.isEmpty { result += isInList && wasInList ? "\n" : "\n\n" }
            result += piece
            wasInList = isInList
        }
        return result.isEmpty ? "" : result + "\n"
    }

    private static func text(_ table: Table) -> String {
        var lines = table.rows.enumerated().map { row, cells in
            "| " + cells.map { cell in
                cell.paragraphs.map { text($0.runs, isBold: row == 0) }.joined(separator: "<br>").replacingOccurrences(of: "|", with: "\\|")
            }.joined(separator: " | ") + " |"
        }
        let rules = (0..<table.columnCount).map { column in
            let alignments = Set(table.rows.map { $0[column].paragraphs[0].format.alignment ?? .left })
            return switch alignments.count == 1 ? alignments.first : nil {
            case .center: ":-:"
            case .right: "--:"
            default: "---"
            }
        }
        lines.insert("| " + rules.joined(separator: " | ") + " |", at: 1)
        return lines.joined(separator: "\n")
    }

    // MARK: Text

    /// A look that Markdown writes as marks around the text, from the outside in. Links come last,
    /// because the system does not read other marks inside them.
    private enum Look: CaseIterable {
        case bold, italic, struck, link

        /// The marks for a format, or `nil` if it does not have this look.
        func marks(for format: TextFormat) -> Marks? {
            switch self {
            case .link:
                guard let link = format.link, !link.hasPrefix("#") else { return nil }
                let isSimple = !link.contains { "()<> \\".contains($0) }
                return Marks(before: "[", after: isSimple ? "](\(link))" : "](<" + link.replacingOccurrences(of: ">", with: "%3E") + ">)")
            case .struck: return format.strikethrough == true ? Marks(before: "~~", after: "~~") : nil
            case .bold: return format.bold == true ? Marks(before: "**", after: "**") : nil
            case .italic: return format.italic == true ? Marks(before: "*", after: "*") : nil
            }
        }
    }

    private struct Marks: Equatable { let before: String, after: String }

    /// `isBold` means the text is bold anyway, as in a heading, so it needs no marks.
    private static func text(_ runs: [Run], isBold: Bool) -> String {
        var looks = Look.allCases.filter { $0 != .bold || !isBold }
        while true {
            let result = wrapped(runs, in: looks)
            // Some looks that overlap in the middle of a word cannot be written. The text matters more.
            if looks.isEmpty || reads(result, as: runs.map(\.text).joined()) { return result }
            looks.remove(at: max(looks.count - 2, 0))
        }
    }

    /// Whether some Markdown shows exactly this text, without any marks that did not work.
    private static func reads(_ markdown: String, as text: String) -> Bool {
        guard markdown != text else { return true }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markdown, options: options)).map { String($0.characters) == text } ?? true
    }

    /// Puts marks around neighbors that share a look, one kind of mark at a time. `previous` and
    /// `next` are the characters beside these runs.
    private static func wrapped(_ runs: [Run], in looks: [Look], after previous: Character? = nil, before next: Character? = nil) -> String {
        guard let look = looks.first else {
            let text = runs.map(\.text).joined()
            // In the text of a link, an address is nothing special.
            return runs.first.flatMap { Look.link.marks(for: $0.format) } == nil ? escapedAroundAddresses(text) : escaped(text)
        }
        let others = Array(looks.dropFirst())
        var result = "", start = runs.startIndex
        while start < runs.endIndex {
            let marks = look.marks(for: runs[start].format)
            let end = runs[start...].firstIndex { look.marks(for: $0.format) != marks } ?? runs.endIndex
            let group = Array(runs[start..<end])
            let previous = start > runs.startIndex ? edge(of: runs[start - 1], atStart: false) : previous
            let next = end < runs.endIndex ? edge(of: runs[end], atStart: true) : next
            start = end
            guard let marks else {
                result += wrapped(group, in: others, after: previous, before: next)
                continue
            }
            let (before, inner, after) = look == .link ? trimmed(group, after: " ", before: " ") : trimmed(group, after: previous, before: next)
            let inside = wrapped(inner, in: others, after: before.last ?? previous, before: after.first ?? next)
            // Beside a letter, marks around a link or around other marks would show up as text. "***" is fine.
            func clashes(_ neighbor: Character?, _ edge: Character?) -> Bool { isWord(neighbor) && !isWord(edge) && edge != marks.before.first }
            let isReadable = look == .link || !clashes(before.last ?? previous, inside.first) && !clashes(after.first ?? next, inside.last)
            result += escaped(before) + (inside.isEmpty ? "" : isReadable ? marks.before + inside + marks.after : inside) + escaped(after)
        }
        return result
    }

    /// Takes away what cannot be at the edges inside marks: spaces, and punctuation if there is a letter
    /// on the other side. "a**(b)**" would show the stars, but "a(**b**)" works.
    private static func trimmed(_ runs: [Run], after previous: Character?, before next: Character?) -> (before: String, runs: [Run], after: String) {
        var runs = runs, before = "", after = ""
        func isExtra(_ character: Character, _ neighbor: Character?, _ run: Run) -> Bool {
            character.isWhitespace || isWord(neighbor) && !isWord(character) && Look.link.marks(for: run.format) == nil
        }
        while let first = runs.first {
            guard let character = first.text.first else { runs.removeFirst(); continue }
            guard isExtra(character, before.last ?? previous, first) else { break }
            before.append(runs[0].text.removeFirst())
        }
        while let last = runs.last {
            guard let character = last.text.last else { runs.removeLast(); continue }
            guard isExtra(character, after.first ?? next, last) else { break }
            after = String(runs[runs.count - 1].text.removeLast()) + after
        }
        return (before, runs, after)
    }

    /// What a run shows at one end. Links start and end with brackets.
    private static func edge(of run: Run, atStart: Bool) -> Character? {
        Look.link.marks(for: run.format) != nil ? (atStart ? "[" : ")") : atStart ? run.text.first : run.text.last
    }

    /// Letters, digits, and everything else that Markdown does not count as punctuation, such as emoji.
    private static func isWord(_ character: Character?) -> Bool {
        guard let character, !character.isWhitespace, let scalar = character.unicodeScalars.first else { return false }
        if scalar.isASCII { return character.isLetter || character.isNumber }
        return !character.isPunctuation
    }

    /// Readers of Markdown find web addresses by themselves, and take the backslashes in them for a part of the
    /// address. In "<" and ">", an address needs none.
    private static func escapedAroundAddresses(_ text: String) -> String {
        let plain = escaped(text)
        guard plain != text, text.contains("://") || text.contains("www.") else { return plain }
        var result = "", rest = text[...]
        while let match = rest.firstMatch(of: /(?:https?|ftp):\/\/[^\s<>]+|www\.[^\s<>]+/.ignoresCase()) {
            result += escaped(String(rest[..<match.range.lowerBound]))
            let found = String(match.output)
            // Marks at the end belong to the sentence.
            let address = String(found.reversed().drop { "?!.,:;*_~'\")]`\\".contains($0) }.reversed())
            // A backslash right after it would join the address, too.
            let isBeforeMark = rest[match.range.upperBound...].first.map { "<>".contains($0) } ?? false
            if escaped(found) == found, !isBeforeMark {
                result += found
            } else if found.lowercased().hasPrefix("www.") {
                // Only a complete address can be in "<" and ">". This keeps readers from seeing one.
                result += "www\\." + escaped(String(found.dropFirst(4)))
            } else {
                result += "<" + address.replacing(/&(?=#?\w+;)/, with: "&amp;") + ">" + escaped(String(found.dropFirst(address.count)))
            }
            rest = rest[match.range.upperBound...]
        }
        return result + escaped(String(rest))
    }

    private static func escaped(_ text: String) -> String {
        // Most text has nothing to escape, and this runs for every stretch of it.
        guard text.utf8.contains(where: { "\\`*_[]<>~&".utf8.contains($0) }) else { return text }
        return text.reduce(into: "") { result, character in
            if "\\`*_[]<>~".contains(character) { result.append("\\") }
            result.append(character)
        }
        // "&amp;" would turn into "&".
        .replacing(/&(?=#?\w+;)/, with: "\\&")
    }

    /// Stops a heading that ends in " #" from losing it.
    private static func escapedEnd(_ text: String) -> String {
        text.replacing(/\ (#+\s*)$/) { " \\" + $0.1 }
    }

    /// Stops ordinary text such as "1. " or "# " from turning into a list or heading.
    private static func escapedStart(_ text: String) -> String {
        if let first = text.first, "#+-=|".contains(first) { return "\\" + text }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        let rest = text.dropFirst(digits.count)
        if !digits.isEmpty, let mark = rest.first, mark == "." || mark == ")" { return digits + "\\" + rest }
        return text
    }
}
