import EditorCore
import Foundation

/// GitHub Flavored Markdown. Nothing outside this module knows about Markdown.
///
/// The system reads it. `MarkdownWriter` writes it.
public enum MarkdownFile {
    public static let converter = DocumentConverter(
        title: "Markdown",
        typeIdentifier: "net.daringfireball.markdown",
        fileExtension: "md",
        read: { document(from: String(decoding: $0, as: UTF8.self)) },
        write: { Data(MarkdownWriter.text(for: $0).utf8) }
    )

    public static func document(from markdown: String) -> ImportedDocument {
        var reader = MarkdownReader()
        return reader.read(markdown)
    }
}

struct MarkdownReader {
    private typealias Intent = PresentationIntent

    private var blocks: [Block] = []
    private var leftOut: [LeftOutItem] = []
    private var lastItem: Int?
    /// The table being read: its identity, columns, and cells by row.
    private var table: (id: Int, columns: [Intent.TableColumn], rows: [Int: [Int: [Run]]])?

    mutating func read(_ markdown: String) -> ImportedDocument {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible
        )
        let filled = Self.fillingEmptyParts(of: markdown)
        guard let parsed = try? AttributedString(markdown: filled ?? markdown, options: options) else {
            return ImportedDocument(RichDocument(text: markdown))
        }
        var current: Intent?, runs: [Run] = []
        for run in parsed.runs {
            if run.presentationIntent != current {
                finish(current, runs)
                current = run.presentationIntent
                runs = []
            }
            // Marks can split what counts as one character, such as a letter and its accent.
            var text = String(decoding: parsed.utf8[run.range], as: UTF8.self)
            if filled != nil { text = text.replacingOccurrences(of: Self.placeholder, with: "") }
            if let new = read(run, text) { runs.append(new) }
        }
        finish(current, runs)
        finishTable()
        return ImportedDocument(RichDocument(blocks), leftOut: leftOut)
    }

    /// Stands in for missing text. Unicode leaves this character for apps to use as they like.
    private static let placeholder = "\u{F8FE}"

    /// The system leaves out list items and table rows without text, and takes "-" below another item for a
    /// heading. This returns `nil` if there are none.
    private static func fillingEmptyParts(of markdown: String) -> String? {
        // Bytes are much faster to go through than characters, and only ASCII matters here.
        let bytes = markdown.utf8.contains(13) ? markdown.replacingOccurrences(of: "\r\n", with: "\n").utf8 : markdown.utf8
        var lines = bytes.split(separator: 10, omittingEmptySubsequences: false).map { Substring($0) }
        func isSpace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 }
        func isBlank(_ line: Substring.UTF8View) -> Bool { line.allSatisfy(isSpace) }
        /// What is after the marker of a list item, or `nil` for any other line.
        func item(_ index: Int) -> Substring.UTF8View? {
            let line = lines[index].utf8.drop(while: isSpace)
            guard let first = line.first else { return nil }
            if "-*+".utf8.contains(first) { return line.dropFirst() }
            let rest = line.drop { (48...57).contains($0) }
            return rest.startIndex > line.startIndex && rest.first.map(".)".utf8.contains) == true ? rest.dropFirst() : nil
        }
        // The text of an item can also start on the next line, and "-" below other text makes that a heading.
        func isApart(_ index: Int) -> Bool { !lines.indices.contains(index) || isBlank(lines[index].utf8) || item(index) != nil }
        let items = lines.indices.filter { index in item(index).map(isBlank) == true && isApart(index - 1) && isApart(index + 1) }
        let rows = lines.indices.filter { index in lines[index].utf8.contains(124) && lines[index].utf8.allSatisfy { $0 == 124 || isSpace($0) } }
        if items.isEmpty, rows.isEmpty { return nil }
        for index in items { lines[index] += " " + placeholder }
        for index in rows { lines[index].insert(contentsOf: placeholder, at: lines[index].index(after: lines[index].firstIndex(of: "|")!)) }
        return lines.joined(separator: "\n")
    }

    private mutating func read(_ run: AttributedString.Runs.Run, _ text: String) -> Run? {
        if run.imageURL != nil {
            leftOut.add("Images")
            return nil
        }
        let intent = run.inlinePresentationIntent ?? []
        if intent.contains(.blockHTML) || intent.contains(.inlineHTML) {
            // People use this tag to break lines inside table cells.
            if text.lowercased().hasPrefix("<br") { return Run("\n") }
            leftOut.add("HTML", note: "Text between HTML tags was kept where possible.")
            return nil
        }
        if intent.contains(.softBreak) { return Run(" ") }
        if intent.contains(.lineBreak) { return Run("\n") }
        var format = TextFormat()
        if intent.contains(.stronglyEmphasized) { format.bold = true }
        if intent.contains(.emphasized) { format.italic = true }
        if intent.contains(.strikethrough) { format.strikethrough = true }
        if intent.contains(.code) { leftOut.add("Code formatting", note: "The text was kept.") }
        if let link = run.link {
            // Without a scheme, a link points to another file or part of a website.
            format.link = link.scheme == nil ? nil : LinkAddress.completed(link.absoluteString)
            if format.link == nil { leftOut.add("Links to other files or headings", note: "The text was kept.") }
        }
        return Run(text, format)
    }

    private mutating func finish(_ intent: Intent?, _ runs: [Run]) {
        guard let intent, !(runs.isEmpty && intent.components.isEmpty) else { return }
        var format = ParagraphFormat()
        var lists: [Bool] = [], item: Int?, cell: (row: Int, column: Int)?
        for part in intent.components {
            switch part.kind {
            case .header(let level): format.style = NamedStyle(rawValue: "heading\(min(max(level, 1), 6))") ?? .heading1
            case .orderedList: lists.append(true)
            case .unorderedList: lists.append(false)
            case .listItem: item = item ?? part.identity
            case .codeBlock: leftOut.add("Code formatting", note: "The text was kept.")
            case .blockQuote: leftOut.add("Block quotes", note: "The text was kept.")
            case .thematicBreak: return leftOut.add("Horizontal lines")
            case .tableCell(let column): cell = (cell?.row ?? 0, column)
            case .tableRow(let row): cell = (row, cell?.column ?? 0)
            case .table(let columns):
                if table?.id != part.identity {
                    finishTable()
                    table = (part.identity, columns, [:])
                }
            default: break
            }
        }
        if let cell {
            table?.rows[cell.row, default: [:]][cell.column] = runs
            return
        }
        finishTable()
        var paragraphs = runs.lines
        if case .codeBlock = intent.components.first?.kind, paragraphs.last?.isEmpty == true { paragraphs.removeLast() }
        if let isNumbered = lists.first {
            format.indent = min(lists.count - 1, ParagraphFormat.maximumIndent)
            if item == lastItem {
                // A second paragraph in the same item has no marker of its own.
                format.indent = min(format.indent + 1, ParagraphFormat.maximumIndent)
            } else {
                format.list = ListItem(isNumbered ? .numbered : .bulleted)
                let line = paragraphs[0], start = line.first?.text ?? ""
                // The space after the box is missing if there is no text, and on its own if the text starts on the next line.
                let endsHere = line.count == 1 || line.count > 1 && line[1] == Run(" ")
                if let box = ["[ ]", "[x]", "[X]"].first(where: { start.hasPrefix($0 + " ") || start == $0 && endsHere }) {
                    format.list = ListItem(.checklist, isChecked: box != "[ ]")
                    paragraphs[0][0].text.removeFirst(min(4, start.count))
                    if start == box, line.count > 1 { paragraphs[0].remove(at: 1) }
                }
            }
        }
        lastItem = item
        for (index, runs) in paragraphs.enumerated() {
            blocks.append(.paragraph(Paragraph(runs, format: index == 0 ? format : format.forLaterLines)))
        }
    }

    private mutating func finishTable() {
        guard let table else { return }
        self.table = nil
        let count = max(table.columns.count, 1)
        blocks.append(.table(Table(cells: (0...(table.rows.keys.max() ?? 0)).map { row in
            (0..<count).map { column in
                var format = ParagraphFormat()
                if table.columns.indices.contains(column) {
                    switch table.columns[column].alignment {
                    case .center: format.alignment = .center
                    case .right: format.alignment = .right
                    default: break
                    }
                }
                return Cell((table.rows[row]?[column] ?? []).lines.map { runs in
                    Paragraph(runs.map { run in
                        var run = run
                        // The first row is always a heading in Markdown.
                        if row == 0 { run.format.bold = true }
                        return run
                    }, format: format)
                })
            }
        })))
    }
}
