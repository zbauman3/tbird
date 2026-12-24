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
                piece = text(paragraph.runs, isBold: paragraph.format.style.textFormat.bold == true)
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
                } else if piece.isEmpty {
                    // Markdown has no empty paragraphs.
                    wasInList = false
                    continue
                } else if let level = paragraph.format.style == .title ? 1 : paragraph.format.style.headingLevel {
                    piece = String(repeating: "#", count: level) + " " + piece
                } else {
                    piece = escapedStart(piece)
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

    private struct Look: Hashable {
        var link: String?
        var isStruck = false, isBold = false, isItalic = false
    }

    /// `isBold` means the text is bold anyway, as in a heading, so it needs no marks.
    private static func text(_ runs: [Run], isBold: Bool) -> String {
        let runs = runs.map { run in
            let link = run.format.link.flatMap { $0.hasPrefix("#") ? nil : $0 }
            return (text: run.text, look: Look(
                link: link, isStruck: run.format.strikethrough == true,
                isBold: !isBold && run.format.bold == true, isItalic: run.format.italic == true
            ))
        }
        return wrapped(runs[...], in: [\.link, \.isStruck, \.isBold, \.isItalic])
    }

    /// Puts marks around neighbors that share a look, one kind of mark at a time.
    private static func wrapped(_ runs: ArraySlice<(text: String, look: Look)>, in looks: [PartialKeyPath<Look>]) -> String {
        guard let look = looks.first else { return runs.map { escaped($0.text) }.joined() }
        var result = "", start = runs.startIndex
        while start < runs.endIndex {
            let value = runs[start].look[keyPath: look] as! AnyHashable
            let end = runs[start...].firstIndex { $0.look[keyPath: look] as! AnyHashable != value } ?? runs.endIndex
            var group = Array(runs[start..<end])
            start = end
            let marks: (String, String)
            switch value {
            case let link as String:
                let isSimple = !link.contains { "()<> \\".contains($0) }
                marks = ("[", isSimple ? "](\(link))" : "](<" + link.replacingOccurrences(of: ">", with: "%3E") + ">)")
            case true as Bool: marks = look == \Look.isStruck ? ("~~", "~~") : look == \Look.isBold ? ("**", "**") : ("*", "*")
            default:
                result += wrapped(group[...], in: Array(looks.dropFirst()))
                continue
            }
            // Marks only work when they touch the text, so spaces go outside.
            var before = "", after = ""
            while let first = group.first {
                before += first.text.prefix(while: \.isWhitespace)
                group[0].text = String(first.text.drop(while: \.isWhitespace))
                if group[0].text.isEmpty { group.removeFirst() } else { break }
            }
            while let last = group.last {
                let kept = last.text.reversed().drop(while: \.isWhitespace).reversed()
                after = last.text.suffix(last.text.count - kept.count) + after
                group[group.count - 1].text = String(kept)
                if kept.isEmpty { group.removeLast() } else { break }
            }
            let inside = wrapped(group[...], in: Array(looks.dropFirst()))
            result += before + (inside.isEmpty ? "" : marks.0 + inside + marks.1) + after
        }
        return result
    }

    private static func escaped(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            if "\\`*_[]<>~".contains(character) { result.append("\\") }
            result.append(character)
        }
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
