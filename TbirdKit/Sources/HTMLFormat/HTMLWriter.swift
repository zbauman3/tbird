import EditorCore
import Foundation

/// Writes a document as a web page that stands on its own.
///
/// Formatting that someone chose is written on the text itself, so it also survives in apps that
/// take only part of the page from the clipboard. The page's style sheet holds tbird's usual look.
enum HTMLWriter {
    static func page(for document: RichDocument) -> String {
        let title = document.paragraphs.lazy.map(\.paragraph.text).first { !$0.allSatisfy(\.isWhitespace) } ?? "Document"
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width">
        <title>\(escaped(String(title.prefix(100))))</title>
        <style>
        \(styleSheet)
        </style>
        </head>
        <body>
        \(body(for: document))
        </body>
        </html>

        """
    }

    private static let styleSheet: String = {
        let styles = NamedStyle.allCases.map { style in
            let selector = switch style {
            case .normal: "p"
            case .title, .subtitle: "p.\(style.rawValue)"
            default: "h\(style.headingLevel!)"
            }
            var rules = ["margin: \(number(style.spacing.before))pt 0 \(number(style.spacing.after))pt"]
            if style != .normal { rules += look(of: style) }
            return "\(selector) { \(rules.joined(separator: "; ")) }"
        }
        return """
        body { max-width: 540pt; margin: 36pt auto; padding: 0 18pt; font-size: \(number(NamedStyle.normal.textFormat.fontSize!))pt; \
        font-family: -apple-system, system-ui, sans-serif; line-height: \(number(ParagraphFormat.defaultLineSpacing * normalLineHeight)) }
        \(styles.joined(separator: "\n"))
        li { margin: 0 0 2pt }
        li::marker { color: var(--marker-color) }
        table { width: 100%; border-collapse: collapse }
        """
    }()

    private static func look(of style: NamedStyle) -> [String] {
        let format = style.textFormat
        return ["font-size: \(number(format.fontSize!))pt", "font-weight: \(format.bold == true ? "bold" : "normal")"]
            + (format.italic == true ? ["font-style: italic"] : []) + (format.color.map { ["color: \($0.css)"] } ?? [])
    }

    // MARK: Blocks

    private static func body(for document: RichDocument) -> String {
        var lists = Lists()
        var result = ""
        for block in document.blocks {
            switch block {
            case .paragraph(let paragraph): add(paragraph, isInTable: false, to: &result, &lists)
            case .table(let table):
                result += lists.closed(to: 0) + self.table(table) + "\n"
            }
        }
        return (result + lists.closed(to: 0)).trimmingCharacters(in: .newlines)
    }

    /// The lists that are open. Every open list has an open item.
    private struct Lists {
        var open: [(kind: ListKind, format: ParagraphFormat)] = []

        mutating func closed(to count: Int) -> String {
            var result = ""
            while open.count > count { result += "</li>" + (open.removeLast().kind == .numbered ? "</ol>\n" : "</ul>\n") }
            return result
        }

        /// Everything needed before the tag of an item.
        mutating func start(_ kind: ListKind, _ format: ParagraphFormat) -> String {
            let level = format.indent
            var result = closed(to: level + 1)
            if open.count == level + 1, open[level].kind != kind { result += closed(to: level) }
            if open.count == level + 1 {
                open.removeLast()
                result += "</li>\n"
            } else {
                while open.count < level {
                    // A list has to be inside an item. This one only leads to a deeper level.
                    result += Self.tag(kind) + "<li style=\"list-style-type: none\">"
                    open.append((kind, ParagraphFormat()))
                }
                result += Self.tag(kind)
            }
            open.append((kind, format))
            return result
        }

        private static func tag(_ kind: ListKind) -> String {
            switch kind {
            case .bulleted: "<ul>\n"
            case .numbered: "<ol>\n"
            case .checklist: "<ul style=\"list-style-type: none\">\n"
            }
        }
    }

    private static func add(_ paragraph: Paragraph, isInTable: Bool, to result: inout String, _ lists: inout Lists) {
        let format = paragraph.format, isPlain = format.style == .normal
        var content = text(paragraph)
        var style: [String] = []
        let start = format.list.map { lists.start($0.kind, format) }
        // Items pass these on to the lists inside them.
        let outer = format.list == nil ? [] : lists.open.dropLast().map(\.format)
        if let alignment = format.alignment {
            style.append("text-align: " + (alignment == .justified ? "justify" : alignment.rawValue))
        } else if outer.contains(where: { $0.alignment != nil }) {
            style.append("text-align: start")
        }
        if let spacing = format.lineSpacing ?? (outer.contains { $0.lineSpacing != nil } ? ParagraphFormat.defaultLineSpacing : nil) {
            style.append("line-height: \(number(spacing * normalLineHeight))")
        }
        // The style sheet gives the usual space, except where headings are in lists or cells.
        let isUsual = !isInTable && (format.list == nil || isPlain)
        let usual: (before: Double, after: Double) = isInTable ? (0, 0) : (0, 2)
        if let space = format.spaceBefore ?? (isUsual ? nil : usual.before) { style.append("margin-top: \(number(space))pt") }
        if let space = format.spaceAfter ?? (isUsual ? nil : usual.after) { style.append("margin-bottom: \(number(space))pt") }
        if format.style == .title || format.style == .subtitle { style += look(of: format.style) }
        if needsSpaces(paragraph.text) {
            // On an item, this would also show the line breaks between the tags of the lists inside it.
            if format.list == nil { style.append("white-space: pre-wrap") } else { content = "<span style=\"white-space: pre-wrap\">\(content)</span>" }
        }
        let id = format.anchor.map { " id=\"\(escaped($0))\"" } ?? ""
        let tag = switch format.style {
        case .normal: "p"
        case .title, .subtitle: "p class=\"\(format.style.rawValue)\""
        default: "h\(format.style.headingLevel!)"
        }
        let end = "</\(tag.prefix { $0 != " " })>"

        guard let list = format.list, let start else {
            if format.indent > 0 { style.append("margin-left: \(number(Double(format.indent) * indentPoints))pt") }
            result += lists.closed(to: 0) + "<\(tag)\(id)\(attribute(style))>\(content.isEmpty ? "<br>" : content)\(end)\n"
            return
        }
        result += start
        let marker = list.markerColor.map { ["--marker-color: \($0.css)"] } ?? []
        let box = list.kind == .checklist ? "<input type=\"checkbox\" disabled\(list.isChecked ? " checked" : "")>" : ""
        if isPlain {
            // An empty item needs a line of its own, or a list inside it would take its place.
            result += "<li\(id)\(attribute(marker + style))>\(box)\(content.isEmpty ? "<br>" : content)"
        } else {
            result += "<li\(attribute(marker))>\(box)<\(tag)\(id)\(attribute(style))>\(content.isEmpty ? "<br>" : content)\(end)"
        }
    }

    private static func table(_ table: Table) -> String {
        var result = "<table style=\"width: 100%; border-collapse: collapse\">\n<colgroup>"
        result += table.columnWidths.map { "<col style=\"width: \(number($0 * 100))%\">" }.joined() + "</colgroup>\n"
        for (row, height) in zip(table.rows, table.rowHeights) {
            result += "<tr\(attribute(height > 0 ? ["height: \(number(height))pt"] : []))>\n"
            for cell in row {
                let format = cell.format
                var style = [
                    format.borderWidth > 0 ? "border: \(number(format.borderWidth))pt solid \(format.borderColor?.css ?? "currentcolor")" : "border: none",
                    "padding: \(number(format.padding))pt", "vertical-align: \(format.verticalAlignment.rawValue)",
                ]
                if let color = format.background { style.append("background-color: \(color.css)") }
                var lists = Lists(), content = ""
                for paragraph in cell.paragraphs { add(paragraph, isInTable: true, to: &content, &lists) }
                content += lists.closed(to: 0)
                result += "<td\(attribute(style))>\(content.trimmingCharacters(in: .newlines))</td>\n"
            }
            result += "</tr>\n"
        }
        return result + "</table>"
    }

    // MARK: Text

    private static func text(_ paragraph: Paragraph) -> String {
        let base = paragraph.format.style.textFormat
        return paragraph.runs.map { run in
            let format = run.format
            var style: [String] = [], tags: [String] = []
            if let link = format.link { tags.append("a href=\"\(escaped(link))\"") }
            if format.bold == true, base.bold != true { tags.append("strong") }
            if format.bold ?? base.bold != true, let weight = format.fontWeight.flatMap({ weights[$0] }) {
                style.append("font-weight: \(weight)")
            } else if format.bold == false, base.bold == true {
                style.append("font-weight: normal")
            }
            if format.italic == true, base.italic != true { tags.append("em") }
            if format.italic == false, base.italic == true { style.append("font-style: normal") }
            if format.underline == true { tags.append("u") }
            if format.strikethrough == true { tags.append("s") }
            if format.script == .superscript { tags.append("sup") }
            if format.script == .subscript { tags.append("sub") }
            if format.smallCaps == true { style.append("font-variant: small-caps") }
            if let name = format.fontName { style.append("font-family: '\(name.filter { !"'\\;".contains($0) })'") }
            if let size = format.fontSize { style.append("font-size: \(number(size))pt") }
            if let color = format.color { style.append("color: \(color.css)") }
            if let color = format.highlight { style.append("background-color: \(color.css)") }
            if let spacing = format.letterSpacing { style.append("letter-spacing: \(number(spacing))pt") }
            if !style.isEmpty { tags.append("span" + attribute(style)) }
            return tags.map { "<\($0)>" }.joined() + escaped(run.text)
                + tags.reversed().map { "</\($0.prefix { $0 != " " })>" }.joined()
        }.joined()
    }

    private static let weights: [FontWeight: Int] = [
        .thin: 100, .light: 300, .regular: 400, .medium: 500, .semibold: 600, .bold: 700, .heavy: 800, .black: 900,
    ]

    /// Browsers normally join spaces and drop them at the ends of a paragraph.
    private static func needsSpaces(_ text: String) -> Bool {
        text.first == " " || text.last == " " || text.contains("  ") || text.contains("\t")
    }

    private static func attribute(_ style: [String]) -> String {
        style.isEmpty ? "" : " style=\"\(escaped(style.joined(separator: "; ")))\""
    }

    private static func escaped(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            default: result.append(character)
            }
        }
    }

    /// Always with a period, whatever the Mac's region uses.
    private static func number(_ value: Double) -> String {
        let rounded = (value * 1000).rounded() / 1000
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}
