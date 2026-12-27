import EditorCore
import Foundation

/// Brings an edited copy back into a document without losing what the copy could not hold.
///
/// An outside format such as Markdown has no fonts, colors, or spacing. To see what an edit changed,
/// this compares three versions: the document, the document as the format shows it (`shown`), and the
/// edited copy (`edited`). What is the same in `shown` and `edited` was not touched, so the document
/// keeps its own. This works for each paragraph, word, and property, and for any format.
enum FormatMerge {
    /// The changes to make, from the end to the start, so that each range stays right.
    static func changes(to document: RichDocument, shown: RichDocument, edited: RichDocument) -> [BlockReplacement] {
        let blocks = document.blocks, shown = visible(shown), edited = visible(edited)
        guard !shown.isEmpty else {
            // Whatever is there cannot be seen, such as empty lines.
            return edited.isEmpty ? [] : [BlockReplacement(blocks.indices, with: edited)]
        }
        let origins = origins(of: shown, in: blocks)
        /// Where each shown block starts, and with it the empty paragraphs after it.
        var starts = [Int](repeating: blocks.count, count: shown.count + 1)
        for index in shown.indices.reversed() { starts[index] = origins[index] ?? starts[index + 1] }

        var changes: [BlockReplacement] = []
        let sources = Matching.sources(of: edited, in: shown, text: text)
        var next = 0, added: [Block] = []
        func finish(upTo source: Int) {
            // New blocks go right after the one before them.
            var position = next == 0 ? starts[0] : min(starts[next - 1] + 1, starts[next])
            if next > 0, origins[next - 1] == nil { position = starts[next] }
            if next < source {
                if !added.isEmpty { changes.append(BlockReplacement(position..<position, with: added)) }
                changes.append(BlockReplacement(starts[next]..<starts[source], with: []))
            } else if !added.isEmpty {
                changes.append(BlockReplacement(position..<position, with: added))
            }
            added = []
        }
        for (index, block) in edited.enumerated() {
            guard let source = sources[index] else {
                added.append(block)
                continue
            }
            finish(upTo: source)
            next = source + 1
            if block != shown[source] {
                if let origin = origins[source] {
                    changes.append(BlockReplacement(origin..<(origin + 1), with: [merged(blocks[origin], shown[source], block)]))
                } else {
                    changes.append(BlockReplacement(starts[source]..<starts[source], with: [block]))
                }
            }
        }
        finish(upTo: shown.count)
        return changes.filter { !$0.range.isEmpty || !$0.blocks.isEmpty }.reversed()
    }

    /// Where each shown block is in the document. Formats may leave out empty paragraphs, but everything else
    /// is there in the same order, even if the words come out a little different.
    private static func origins(of shown: [Block], in blocks: [Block]) -> [Int?] {
        let filled = blocks.indices.filter { !isEmptyLine(blocks[$0]) }
        if filled.count == shown.count { return filled }
        return Matching.sources(of: shown.map(text), in: blocks.map(text)) { $0 }
    }

    private static func isEmptyLine(_ block: Block) -> Bool {
        if case .paragraph(let paragraph) = block { paragraph.format.list == nil && text(paragraph).isEmpty } else { false }
    }

    /// Without the empty paragraph that every document ends with when there is nothing else to end with.
    private static func visible(_ document: RichDocument) -> [Block] {
        if case .paragraph(let last) = document.blocks.last, last.length == 0, last.format.list == nil { document.blocks.dropLast() } else { document.blocks }
    }

    private static func text(_ block: Block) -> String {
        switch block {
        case .paragraph(let paragraph): text(paragraph)
        case .table(let table): "\u{1D}" + table.rows.map(text).joined(separator: "\u{1E}")
        }
    }

    private static func text(_ row: [Cell]) -> String { row.map { $0.paragraphs.map(text).joined(separator: "\n") }.joined(separator: " \u{1F} ") }
    private static func text(_ paragraph: Paragraph) -> String { paragraph.text.trimmingCharacters(in: .whitespaces) }

    // MARK: Merging

    private static func merged(_ old: Block, _ shown: Block, _ new: Block) -> Block {
        switch (old, shown, new) {
        case (.paragraph(let old), .paragraph(let shown), .paragraph(let new)): .paragraph(merged(old, shown, new))
        case (.table(let old), .table(let shown), .table(let new)): .table(merged(old, shown, new))
        default: new
        }
    }

    private static func merged(_ old: Table, _ shown: Table, _ new: Table) -> Table {
        guard old.rows.count == shown.rows.count, old.columnCount == shown.columnCount, old.columnCount == new.columnCount else { return new }
        let sources = Matching.sources(of: new.rows, in: shown.rows, text: text)
        var last = 0
        let rows = new.rows.enumerated().map { index, cells in
            // A new row looks like the one above it.
            last = sources[index] ?? last
            return cells.enumerated().map { column, cell in
                let format = old.rows[last][column].format
                guard let source = sources[index] else { return Cell(cell.paragraphs, format: format) }
                return Cell(merged(old.rows[source][column].paragraphs, shown.rows[source][column].paragraphs, cell.paragraphs), format: format)
            }
        }
        return Table(cells: rows, columnWidths: old.columnWidths, rowHeights: sources.map { $0.map { old.rowHeights[$0] } ?? 0 })
    }

    private static func merged(_ old: [Paragraph], _ shown: [Paragraph], _ new: [Paragraph]) -> [Paragraph] {
        if new == shown { return old }
        guard old.count == shown.count else { return new }
        let sources = Matching.sources(of: new, in: shown, text: text)
        return new.enumerated().map { index, paragraph in sources[index].map { merged(old[$0], shown[$0], paragraph) } ?? paragraph }
    }

    static func merged(_ old: Paragraph, _ shown: Paragraph, _ new: Paragraph) -> Paragraph {
        var format = old.format
        func take<Value: Equatable>(_ property: WritableKeyPath<ParagraphFormat, Value>) {
            if new.format[keyPath: property] != shown.format[keyPath: property] { format[keyPath: property] = new.format[keyPath: property] }
        }
        take(\.style); take(\.alignment); take(\.lineSpacing); take(\.spaceBefore); take(\.spaceAfter); take(\.indent)
        take(\.list)
        format.list?.markerColor = new.format.list?.markerColor ?? old.format.list?.markerColor
        return Paragraph(runs(old, shown, new), format: format)
    }

    private static func runs(_ old: Paragraph, _ shown: Paragraph, _ new: Paragraph) -> [Run] {
        // Formats may leave out spaces at the edges.
        guard shown.length > 0, let found = old.text.range(of: shown.text), old.text[..<found.lowerBound].allSatisfy(\.isWhitespace),
              old.text[found.upperBound...].allSatisfy(\.isWhitespace) else { return new.runs }
        let offset = found.lowerBound.utf16Offset(in: old.text)
        let shownWords = words(shown), newWords = words(new)
        var starts = [offset]
        for word in shownWords { starts.append(starts.last! + word.text.utf16.count) }

        var pieces = [[Run]](repeating: [], count: newWords.count)
        let gaps = Matching.gaps(shownWords, newWords) { from, to in pieces[to] = old.runs(in: starts[from]..<starts[from + 1]) }
        for (from, to) in gaps {
            for (index, position) in to.enumerated() {
                // New words look like the ones they replace, or else like the one before them.
                let source = from.isEmpty ? max(from.lowerBound - 1, 0) : min(from.lowerBound + index, from.upperBound - 1)
                let look = old.runs(in: starts[source]..<starts[source + 1])[0].format
                pieces[position] = [Run(newWords[position].text, merged(look, shownWords[source].format, newWords[position].format))]
            }
        }
        return old.runs(in: 0..<offset) + pieces.joined() + old.runs(in: starts.last!..<old.length)
    }

    private static func merged(_ old: TextFormat, _ shown: TextFormat, _ new: TextFormat) -> TextFormat {
        var format = old
        func take<Value: Equatable>(_ property: WritableKeyPath<TextFormat, Value>) {
            if new[keyPath: property] != shown[keyPath: property] { format[keyPath: property] = new[keyPath: property] }
        }
        take(\.bold); take(\.italic); take(\.underline); take(\.strikethrough); take(\.smallCaps); take(\.script)
        take(\.fontName); take(\.fontSize); take(\.fontWeight); take(\.color); take(\.highlight); take(\.letterSpacing); take(\.link)
        return format
    }

    /// Words and what is between them, each with one format.
    private static func words(_ paragraph: Paragraph) -> [Run] {
        paragraph.runs.flatMap { run in
            var result: [Run] = [], wasWord = false
            for character in run.text {
                let isWord = character.isLetter || character.isNumber
                if isWord, wasWord { result[result.count - 1].text.append(character) } else { result.append(Run(String(character), run.format)) }
                wasWord = isWord
            }
            return result
        }
    }
}
