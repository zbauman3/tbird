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
        guard let parsed = try? AttributedString(markdown: markdown, options: options) else {
            return ImportedDocument(RichDocument(text: markdown))
        }
        var current: Intent?, runs: [Run] = []
        for run in parsed.runs {
            if run.presentationIntent != current {
                finish(current, runs)
                current = run.presentationIntent
                runs = []
            }
            if let new = read(run, String(parsed[run.range].characters)) { runs.append(new) }
        }
        finish(current, runs)
        finishTable()
        return ImportedDocument(RichDocument(blocks), leftOut: leftOut)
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
        var paragraphs = Self.lines(runs)
        if case .codeBlock = intent.components.first?.kind, paragraphs.last?.isEmpty == true { paragraphs.removeLast() }
        if let isNumbered = lists.first {
            format.indent = min(lists.count - 1, ParagraphFormat.maximumIndent)
            if item == lastItem {
                // A second paragraph in the same item has no marker of its own.
                format.indent = min(format.indent + 1, ParagraphFormat.maximumIndent)
            } else {
                format.list = ListItem(isNumbered ? .numbered : .bulleted)
                let start = paragraphs[0].first?.text ?? ""
                // The space after the box is missing if there is no text.
                if let box = ["[ ]", "[x]", "[X]"].first(where: { start.hasPrefix($0 + " ") || start == $0 && paragraphs[0].count == 1 }) {
                    format.list = ListItem(.checklist, isChecked: box != "[ ]")
                    paragraphs[0][0].text.removeFirst(min(4, start.count))
                }
            }
        }
        lastItem = item
        for (index, runs) in paragraphs.enumerated() {
            if index > 0, format.list != nil {
                format.list = nil
                format.indent = min(format.indent + 1, ParagraphFormat.maximumIndent)
            }
            blocks.append(.paragraph(Paragraph(runs, format: format)))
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
                return Cell(Self.lines(table.rows[row]?[column] ?? []).map { runs in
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

    /// Splits runs into lines, because a tbird paragraph cannot hold a line break.
    private static func lines(_ runs: [Run]) -> [[Run]] {
        var result: [[Run]] = [[]]
        for run in runs {
            for (index, part) in run.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
                if index > 0 { result.append([]) }
                if !part.isEmpty { result[result.count - 1].append(Run(String(part), run.format)) }
            }
        }
        return result
    }
}
