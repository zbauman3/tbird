import Synchronization

public enum Block: Hashable, Sendable {
    case paragraph(Paragraph)
    case table(Table)

    /// The same block with every paragraph changed, also those inside table cells.
    public func mapParagraphs(_ transform: (Paragraph) -> Paragraph) -> Block {
        switch self {
        case .paragraph(let paragraph): return .paragraph(transform(paragraph))
        case .table(var table):
            for row in table.rows.indices {
                for column in table.rows[row].indices {
                    table.rows[row][column].paragraphs = table.rows[row][column].paragraphs.map(transform)
                }
            }
            return .table(table)
        }
    }
}

/// Where a paragraph sits in a document.
public enum ParagraphLocation: Hashable, Sendable {
    case body(block: Int)
    case cell(block: Int, row: Int, column: Int, index: Int)

    public var block: Int {
        switch self {
        case .body(let block), .cell(let block, _, _, _): block
        }
    }

    public var isInTable: Bool {
        if case .cell = self { true } else { false }
    }
}

/// A paragraph together with its position in the document.
public struct LocatedParagraph: Sendable {
    public let paragraph: Paragraph
    public let location: ParagraphLocation
    /// The position of the paragraph's first character.
    public let start: Int
    public let length: Int
    /// The position after the last character, before the line break.
    public var end: Int { start + length }
    public var range: Range<Int> { start..<end }
}

/// The content of a document, independent of any UI.
///
/// Every position is an offset into one stretch of text made of all paragraphs in order, with one
/// line break between neighbors. Table cells are included, row by row. This is what lets menus,
/// the text view, and voice all describe a selection the same way.
///
/// The last block is always a paragraph, so there is always somewhere to type after a table.
public struct RichDocument: Hashable, Sendable {
    public private(set) var blocks: [Block] {
        didSet { index = ParagraphIndex() }
    }
    private var index = ParagraphIndex()

    public init(_ blocks: [Block] = []) {
        self.blocks = blocks
        restoreEnding()
    }

    public init(text: String) {
        self.init(Self.paragraphs(from: text).map { .paragraph($0) })
    }

    /// Copies that nobody changed are equal without a look at their content.
    public static func == (a: RichDocument, b: RichDocument) -> Bool { a.index === b.index || a.blocks == b.blocks }

    public func hash(into hasher: inout Hasher) { hasher.combine(blocks) }

    // MARK: Reading

    /// Every paragraph with its position. Asking again is free until the document changes.
    public var paragraphs: [LocatedParagraph] { index.paragraphs(of: blocks) }

    public var text: String { paragraphs.map(\.paragraph.text).joined(separator: "\n") }
    public var length: Int { paragraphs.last!.end }
    /// Whether there is nothing in it. A table counts as content, even without text, because a paragraph follows it.
    public var isEmpty: Bool { length == 0 }

    /// The format set directly on the text at a position, or before it at the end of a paragraph.
    func textFormat(at position: Int) -> TextFormat {
        let item = paragraph(at: position)
        return item.paragraph.textFormat(at: position - item.start)
    }

    public func clamped(_ range: Range<Int>) -> Range<Int> {
        range.clamped(to: 0..<length)
    }

    /// The paragraph that a position is in.
    public func paragraph(at position: Int) -> LocatedParagraph {
        let all = paragraphs
        return all[min(all.firstIndex { $0.end >= position }, all.count - 1)]
    }

    /// The paragraphs of one block, which are several in a table.
    public func paragraphs(ofBlock block: Int) -> ArraySlice<LocatedParagraph> {
        let all = paragraphs
        return all[all.firstIndex { $0.location.block >= block }..<all.firstIndex { $0.location.block > block }]
    }

    /// The paragraphs a range touches. An empty range touches the paragraph it is in.
    public func paragraphs(touching range: Range<Int>) -> [LocatedParagraph] {
        paragraphs(touching: [range]).map(\.item)
    }

    /// The paragraphs that each range touches, together with that range. Much faster than asking for one range at a time.
    public func paragraphs(touching ranges: [Range<Int>]) -> [(item: LocatedParagraph, range: Range<Int>)] {
        let all = paragraphs
        return ranges.flatMap { range in
            var touched = all[all.firstIndex { $0.end >= range.lowerBound }...].prefix { $0.start <= range.upperBound }
            // A selection that ends at the very start of a paragraph does not include that paragraph.
            if touched.count > 1, touched.last!.start == range.upperBound { touched.removeLast() }
            return touched.map { ($0, range) }
        }
    }

    public func table(at block: Int) -> Table? {
        if blocks.indices.contains(block), case .table(let table) = blocks[block] { table } else { nil }
    }

    /// Whether a range holds a whole table and goes on beyond it. Then it is about the table itself, and not
    /// only about the text in its cells.
    private func covers(_ block: Int, _ range: Range<Int>) -> Bool {
        guard table(at: block) != nil, let first = paragraphs(ofBlock: block).first, let last = paragraphs(ofBlock: block).last else { return false }
        return range.lowerBound <= first.start && range.upperBound >= last.end && range != first.start..<last.end
    }

    /// The part of a range that is next to one of its ends, without crossing the edge of a table or of a cell.
    func upToTableEdge(_ range: Range<Int>, from end: Direction) -> Range<Int> {
        let items = paragraphs[paragraphs.firstIndex { $0.end >= range.lowerBound }...paragraphs.lastIndex { $0.start <= range.upperBound }]
        func isSamePlace(_ a: LocatedParagraph, _ b: LocatedParagraph) -> Bool {
            // Paragraphs on both sides of a table are not in the same place.
            Self.shareContainer(a.location, b.location) && b.location.block - a.location.block <= 1
        }
        switch end {
        case .backward:
            guard let edge = zip(items, items.dropFirst()).first(where: { !isSamePlace($0, $1) }) else { return range }
            return range.lowerBound..<min(edge.0.end, range.upperBound)
        case .forward:
            guard let edge = zip(items, items.dropFirst()).reversed().first(where: { !isSamePlace($0, $1) }) else { return range }
            return max(edge.1.start, range.lowerBound)..<range.upperBound
        }
    }

    /// Copies the content of a range, for the clipboard. A table stays one if the range covers it and goes on beyond it.
    public func content(in range: Range<Int>) -> RichDocument {
        let touched = paragraphs(touching: range)
        var result: [Block] = []
        var copiedTable: Int?
        for item in touched {
            let block = item.location.block
            if block == copiedTable { continue }
            if let table = table(at: block), covers(block, range) {
                copiedTable = block
                result.append(.table(table))
                continue
            }
            let local = max(range.lowerBound - item.start, 0)..<max(min(range.upperBound, item.end) - item.start, 0)
            result.append(.paragraph(Paragraph(item.paragraph.runs(in: local), format: item.paragraph.format)))
        }
        if range.upperBound > (touched.last?.end ?? 0) { result.append(.paragraph(Paragraph())) }
        return RichDocument(result)
    }

    // MARK: Changing

    /// Splits text at line breaks into paragraphs that share a format. Only the first one keeps the
    /// anchor, because links need one clear place to go.
    static func paragraphs(
        from text: String, format: ParagraphFormat = ParagraphFormat(), textFormat: TextFormat = TextFormat()
    ) -> [Paragraph] {
        text.split(omittingEmptySubsequences: false) { $0.isNewline }.enumerated().map { index, line in
            var format = format
            if index > 0 { format.anchor = nil }
            return Paragraph([Run(String(line), textFormat)], format: format)
        }
    }

    mutating func updateParagraph(at location: ParagraphLocation, _ change: (inout Paragraph) -> Void) {
        switch (location, blocks[location.block]) {
        case (.body(let block), .paragraph(var paragraph)):
            change(&paragraph)
            blocks[block] = .paragraph(paragraph)
        case (.cell(let block, let row, let column, let index), .table):
            updateTable(at: block) { change(&$0.rows[row][column].paragraphs[index]) }
        default:
            preconditionFailure("The location does not match the document")
        }
    }

    mutating func updateTable(at block: Int, _ change: (inout Table) -> Void) {
        guard case .table(var table) = blocks[block] else { return }
        // While the document has the table, too, changing one cell would copy all others.
        blocks[block] = .paragraph(Paragraph())
        change(&table)
        blocks[block] = .table(table)
    }

    /// The stretch of blocks to replace, so that this document becomes the other one.
    func difference(to other: RichDocument) -> BlockReplacement {
        let new = other.blocks, shorter = min(blocks.count, new.count)
        var start = 0, end = 0
        while start < shorter, blocks[start] == new[start] { start += 1 }
        while end < shorter - start, blocks[blocks.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
        return BlockReplacement(start..<blocks.count - end, with: Array(new[start..<new.count - end]))
    }

    mutating func apply(_ difference: BlockReplacement) {
        blocks.replaceSubrange(difference.range, with: difference.blocks)
    }

    /// Replaces text in many places in one pass, each time with the look of what was there. The places
    /// are in order, and do not overlap. `selection` stays at the same place in the text.
    mutating func replace(_ replacements: [TextReplacement], keeping selection: inout Range<Int>) {
        var all = paragraphs, index = all.count - 1
        // From the end, so that what is before each range stays where it was.
        for replacement in replacements.reversed() {
            let range = replacement.range, text = replacement.text, growth: Int
            while all[index].start > range.lowerBound { index -= 1 }
            let item = all[index]
            if range.upperBound <= item.end, !text.contains(where: \.isNewline) {
                let local = range.lowerBound - item.start..<range.upperBound - item.start
                updateParagraph(at: item.location) { $0.replace(local, with: text) }
                growth = text.utf16.count - range.count
            } else {
                let before = length
                let lines = Self.paragraphs(from: text, format: item.paragraph.format, textFormat: textFormat(at: range.lowerBound))
                replace(range, with: text.isEmpty ? [] : lines.map { .paragraph($0) })
                growth = length - before
                // A table that began here can be gone, so that text before it is in another place now.
                all = paragraphs
                index = min(index, all.count - 1)
            }
            func move(_ position: Int) -> Int {
                position >= range.upperBound ? position + growth : position > range.lowerBound ? range.upperBound + growth : position
            }
            selection = move(selection.lowerBound)..<move(selection.upperBound)
        }
    }

    /// The replacements have to go from the end of the document to its start, so that each range stays right.
    /// `selection` stays at the same place in the text.
    mutating func replaceBlocks(_ replacements: [BlockReplacement], keeping selection: inout Range<Int>) {
        var starts = [0]
        for block in blocks { starts.append(starts.last! + Self.text(of: [block]).utf16.count) }
        for replacement in replacements {
            let range = replacement.range.clamped(to: blocks.indices)
            let old = Self.text(of: blocks[range]), new = Self.text(of: replacement.blocks)
            let start = starts[range.lowerBound], length = old.utf16.count, growth = new.utf16.count - length
            func move(_ position: Int) -> Int {
                if position < start { return position }
                if position >= start + length { return position + growth }
                return start + Range(at: position - start).moved(from: old, to: new).lowerBound
            }
            let lower = move(selection.lowerBound)
            selection = lower..<max(move(selection.upperBound), lower)
            blocks.replaceSubrange(range, with: replacement.blocks)
        }
        restoreEnding()
    }

    /// Every paragraph with the line break after it, so that lengths add up.
    private static func text(of blocks: some Sequence<Block>) -> String {
        var text = ""
        for block in blocks {
            switch block {
            case .paragraph(let paragraph): text += paragraph.text + "\n"
            case .table(let table): for cell in table.rows.joined() { for paragraph in cell.paragraphs { text += paragraph.text + "\n" } }
            }
        }
        return text
    }

    /// Formatting moves no text, so all places can be looked up once.
    mutating func format(_ places: [Range<Int>], _ changes: [FormatChange]) {
        for (item, range) in paragraphs(touching: places) {
            let local = max(range.lowerBound - item.start, 0)..<max(min(range.upperBound, item.end) - item.start, 0)
            for change in changes {
                switch change {
                case .text(let change):
                    if !local.isEmpty { updateParagraph(at: item.location) { $0.transform(local) { change.apply(to: &$0.format) } } }
                case .paragraph(let change): updateParagraph(at: item.location) { change.apply(to: &$0.format) }
                case .cell(let change):
                    guard case .cell(let block, let row, let column, _) = item.location else { continue }
                    updateTable(at: block) { change.apply(to: &$0.rows[row][column].format) }
                }
            }
        }
    }

    mutating func insertParagraph(atBlock block: Int) { blocks.insert(.paragraph(Paragraph()), at: block) }

    mutating func removeBlock(at block: Int) {
        blocks.remove(at: block)
        restoreEnding()
    }

    /// `change` also gets the style of the paragraph that the run is in.
    mutating func transformRuns(in range: Range<Int>, _ change: (inout Run, NamedStyle) -> Void) {
        for item in paragraphs(touching: range) {
            let local = max(range.lowerBound - item.start, 0)..<max(min(range.upperBound, item.end) - item.start, 0)
            if !local.isEmpty { updateParagraph(at: item.location) { $0.transform(local) { change(&$0, item.paragraph.format.style) } } }
        }
    }

    /// Replaces a range with new blocks and returns the position after them.
    ///
    /// The first and last paragraphs join the text around the range. When a range covers only part
    /// of a table, or nothing but the table, its cells are emptied and the table stays. Tables inside a
    /// cell become text.
    @discardableResult
    mutating func replace(_ range: Range<Int>, with content: [Block]) -> Int {
        let range = clamped(range)
        let all = paragraphs
        let first = all[all.lastIndex { $0.start <= range.lowerBound }]
        let last = all[all.lastIndex { $0.start <= range.upperBound }]

        // A table at one end goes away as a whole. Then the text at the other end decides how what stays looks.
        let startsWithTable = first.location.isInTable && covers(first.location.block, range)
        let endsWithTable = last.location.isInTable && covers(last.location.block, range)
        let start = startsWithTable ? .body(block: first.location.block) : first.location
        let end = endsWithTable ? .body(block: last.location.block) : last.location

        guard Self.shareContainer(start, end) else {
            for part in separateParts(of: range, from: start, to: end).reversed() where !part.isEmpty {
                replace(part, with: [])
            }
            return replace(range.lowerBound..<range.lowerBound, with: content)
        }

        let lengthAfter = length - range.upperBound
        let before = startsWithTable ? [] : first.paragraph.runs(in: 0..<(range.lowerBound - first.start))
        let after = endsWithTable ? [] : last.paragraph.runs(in: (range.upperBound - last.start)..<last.length)
        let content = start.isInTable ? Self.flattened(content) : content
        let usual = startsWithTable && endsWithTable ? ParagraphFormat() : nil
        let joined = Self.join(
            before, usual ?? (startsWithTable ? last : first).paragraph.format, content, after, usual ?? (endsWithTable ? first : last).paragraph.format)

        switch (start, end) {
        case (.body(let from), .body(let to)):
            blocks.replaceSubrange(from...to, with: joined)
        case (.cell(let block, let row, let column, let from), .cell(_, _, _, let to)):
            updateTable(at: block) { table in
                table.rows[row][column].paragraphs.replaceSubrange(from...to, with: joined.compactMap {
                    if case .paragraph(let paragraph) = $0 { paragraph } else { nil }
                })
            }
        default:
            break
        }
        restoreEnding()
        // What follows the range did not change, so it shows where the new content ends.
        return length - lengthAfter
    }

    /// Replaces a range with content that keeps its look, as when pasting or moving text.
    ///
    /// Text that joins a paragraph with another style brings the look of its old style along. An
    /// empty paragraph takes on the style of a single pasted paragraph, unless it is in a list.
    @discardableResult
    mutating func replace(_ range: Range<Int>, withFormatted content: [Block]) -> Int {
        let range = clamped(range), all = paragraphs
        let first = all[all.lastIndex { $0.start <= range.lowerBound }]
        let last = all[all.lastIndex { $0.start <= range.upperBound }]
        guard case .paragraph(let pasted) = content.first else { return replace(range, with: content) }
        let startsWithTable = first.location.isInTable && covers(first.location.block, range)
        let old = startsWithTable ? ParagraphFormat() : first.paragraph.format
        let isEmpty = range.lowerBound == first.start && range.upperBound == last.end
        if content.count == 1, isEmpty, old.list == nil, pasted.format.style != old.style || pasted.format.list != nil {
            let end = replace(range, with: content)
            updateParagraph(at: startsWithTable ? .body(block: first.location.block) : first.location) { paragraph in
                paragraph.format = pasted.format
                paragraph.format.anchor = old.anchor
            }
            return end
        }
        var content = content
        if content.count == 1 || range.lowerBound > first.start {
            content[0] = .paragraph(pasted.withLook(for: old.style))
        }
        return replace(range, with: content)
    }

    private static func shareContainer(_ a: ParagraphLocation, _ b: ParagraphLocation) -> Bool {
        switch (a, b) {
        case (.body, .body): true
        case (.cell(let b1, let r1, let c1, _), .cell(let b2, let r2, let c2, _)): b1 == b2 && r1 == r2 && c1 == c2
        default: false
        }
    }

    /// Splits a range that crosses a table's edge into parts that can each be emptied safely. `start` and
    /// `end` are where it begins and ends, and a table that goes away as a whole counts as part of the body.
    private func separateParts(of range: Range<Int>, from start: ParagraphLocation, to end: ParagraphLocation) -> [Range<Int>] {
        var parts: [Range<Int>] = []
        for block in Set([start, end].filter(\.isInTable).map(\.block)) {
            var cells: [[Int]: Range<Int>] = [:]
            for item in paragraphs(ofBlock: block) {
                guard case .cell(_, let row, let column, _) = item.location else { continue }
                let start = cells[[row, column]]?.lowerBound ?? item.start
                cells[[row, column]] = start..<item.end
            }
            parts += cells.values.filter { $0.overlaps(range) }.map { $0.clamped(to: range) }
        }
        let first = start.isInTable ? start.block + 1 : start.block, last = end.isInTable ? end.block - 1 : end.block
        if first <= last {
            parts.append(max(paragraphs(ofBlock: first).first!.start, range.lowerBound)..<min(paragraphs(ofBlock: last).last!.end, range.upperBound))
        }
        return parts.sorted { $0.lowerBound < $1.lowerBound }
    }

    private static func join(
        _ before: [Run], _ beforeFormat: ParagraphFormat, _ content: [Block], _ after: [Run], _ afterFormat: ParagraphFormat
    ) -> [Block] {
        if content.isEmpty {
            // Deleting everything before a paragraph should not change how that paragraph looks.
            return [.paragraph(Paragraph(before + after, format: before.isEmpty && !after.isEmpty ? afterFormat : beforeFormat))]
        }
        if content.count == 1, case .paragraph(let only) = content[0] {
            return [.paragraph(Paragraph(before + only.runs + after, format: beforeFormat))]
        }
        var result = content
        if case .paragraph(let paragraph) = result[0] {
            let format = before.isEmpty ? paragraph.format : beforeFormat
            result[0] = .paragraph(Paragraph(before + paragraph.runs, format: format))
        } else if !before.isEmpty {
            result.insert(.paragraph(Paragraph(before, format: beforeFormat)), at: 0)
        }
        if case .paragraph(let paragraph) = result[result.count - 1] {
            result[result.count - 1] = .paragraph(Paragraph(paragraph.runs + after, format: paragraph.format))
        } else {
            result.append(.paragraph(Paragraph(after, format: afterFormat)))
        }
        return result
    }

    private static func flattened(_ content: [Block]) -> [Block] {
        content.flatMap { block -> [Block] in
            guard case .table(let table) = block else { return [block] }
            return table.rows.flatMap { $0.flatMap { $0.paragraphs.map { .paragraph($0) } } }
        }
    }

    private mutating func restoreEnding() {
        if case .paragraph = blocks.last { return }
        blocks.append(.paragraph(Paragraph()))
    }
}

/// Where each paragraph of one version of a document is.
///
/// Nearly everything starts by looking up a position, often many times for one key, so this is worked
/// out once, when somebody asks. Copies of a document share it until one of them changes.
private final class ParagraphIndex: Sendable {
    private let known = Mutex<[LocatedParagraph]?>(nil)

    func paragraphs(of blocks: [Block]) -> [LocatedParagraph] {
        known.withLock { known in
            if let known { return known }
            let found = Self.find(in: blocks)
            known = found
            return found
        }
    }

    private static func find(in blocks: [Block]) -> [LocatedParagraph] {
        var result: [LocatedParagraph] = []
        result.reserveCapacity(blocks.count)
        var start = 0
        func add(_ paragraph: Paragraph, _ location: ParagraphLocation) {
            let length = paragraph.length
            result.append(LocatedParagraph(paragraph: paragraph, location: location, start: start, length: length))
            start += length + 1
        }
        for (block, content) in blocks.enumerated() {
            switch content {
            case .paragraph(let paragraph):
                add(paragraph, .body(block: block))
            case .table(let table):
                for (row, cells) in table.rows.enumerated() {
                    for (column, cell) in cells.enumerated() {
                        for (index, paragraph) in cell.paragraphs.enumerated() {
                            add(paragraph, .cell(block: block, row: row, column: column, index: index))
                        }
                    }
                }
            }
        }
        return result
    }
}

/// Quick searches in paragraphs that are in order, as in a document.
extension [LocatedParagraph] {
    /// The first one that fits. Every paragraph after it has to fit, too.
    func firstIndex(_ fits: (LocatedParagraph) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if fits(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    /// The last one that fits. Every paragraph before it has to fit, too, and at least the first one.
    func lastIndex(_ fits: (LocatedParagraph) -> Bool) -> Int { firstIndex { !fits($0) } - 1 }
}
