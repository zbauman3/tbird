import AppKit
import EditorCore

extension NSAttributedString.Key {
    /// Holds a `MarkerBox` on every character of a list item. The marker is drawn, not typed, so
    /// positions in the text view always match positions in the document.
    static let listMarker = NSAttributedString.Key("tbird.listMarker")
}

final class MarkerBox: NSObject {
    let marker: ListMarker
    let color: NSColor

    init(_ marker: ListMarker, color: NSColor) {
        self.marker = marker
        self.color = color
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? MarkerBox else { return false }
        return other.marker == marker && other.color == color
    }

    override var hash: Int { marker.hashValue }
}

extension NSColor {
    convenience init(_ color: DocumentColor) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }

    /// A text color that can always be read. In dark mode, dark colors are lightened until they
    /// stand out. The document keeps the original color.
    static func legible(_ color: DocumentColor) -> NSColor {
        // With the same name, two of these are equal. Otherwise, colored text would be laid out again with every key.
        NSColor(name: "legible \(color.red) \(color.green) \(color.blue)") { appearance in
            guard appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else { return NSColor(color) }
            func luminance(_ parts: [Double]) -> Double {
                let linear = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
                return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
            }
            // The window's dark background is about 12% white.
            let background = luminance([0.12, 0.12, 0.12])
            var parts = [color.red, color.green, color.blue]
            while (luminance(parts) + 0.05) / (background + 0.05) < 4.5 { parts = parts.map { $0 + (1 - $0) * 0.05 } }
            return NSColor(DocumentColor(red: parts[0], green: parts[1], blue: parts[2]))
        }
    }

    /// Black or white, whichever is easier to read on a background.
    static func readable(on background: DocumentColor) -> NSColor {
        let brightness = 0.299 * background.red + 0.587 * background.green + 0.114 * background.blue
        return brightness > 0.5 ? .black : .white
    }
}

/// A document together with what else decides how its blocks look.
struct DrawnDocument {
    let document: RichDocument
    /// One for each paragraph.
    let markers: [ListMarker?]
    fileprivate let paragraphs: [LocatedParagraph]
    /// For each block, and one more for the end.
    fileprivate let firstParagraphs: [Int]

    init(_ document: RichDocument) {
        self.document = document
        paragraphs = document.paragraphs
        markers = RichDocument.listMarkers(for: paragraphs)
        var first: [Int] = []
        first.reserveCapacity(document.blocks.count + 1)
        for index in paragraphs.indices where paragraphs[index].location.block == first.count { first.append(index) }
        firstParagraphs = first + [paragraphs.count]
    }

    /// Where a block starts, or where the text ends for the one after the last.
    func start(of block: Int) -> Int {
        block < document.blocks.count ? paragraphs[firstParagraphs[block]].start : document.length
    }

    /// The blocks from the start of a range to its end.
    func blocks(around range: Range<Int>) -> Range<Int> {
        document.paragraph(at: range.lowerBound).location.block..<document.paragraph(at: range.upperBound).location.block + 1
    }

    /// A part that is drawn by itself.
    enum Part {
        case blocks(Range<Int>)
        /// The text of one table cell. The table around it stays as it is.
        case cell(block: Int, row: Int, column: Int)
    }

    /// Where a part is in the text, with the line break at its end.
    func range(of part: Part) -> Range<Int> {
        switch part {
        case .blocks(let blocks): return start(of: blocks.lowerBound)..<start(of: blocks.upperBound)
        case .cell(let block, let row, let column):
            let items = paragraphs[paragraphs(inCell: row, column, of: block)]
            return items.first!.start..<items.last!.end + 1
        }
    }

    fileprivate func paragraphs(inCell row: Int, _ column: Int, of block: Int) -> Range<Int> {
        guard let table = document.table(at: block) else { return 0..<0 }
        let before = table.rows[..<row].reduce(0) { $0 + $1.reduce(0) { $0 + $1.paragraphs.count } }
        let first = firstParagraphs[block] + table.rows[row][..<column].reduce(before) { $0 + $1.paragraphs.count }
        return first..<first + table.rows[row][column].paragraphs.count
    }

    /// The parts that looked different in an older document, there and here, in order. Everything between them is the same.
    func changes(since old: DrawnDocument) -> [(old: Part, new: Part)] {
        changedBlocks(since: old).flatMap { change -> [(old: Part, new: Part)] in
            if change.old.count == 1, change.new.count == 1, let cells = changedCells(ofBlock: change.new.lowerBound, since: old, change.old.lowerBound) {
                return cells
            }
            return [(.blocks(change.old), .blocks(change.new))]
        }
    }

    /// The cells with other text, or `nil` if more than that is different about a table.
    private func changedCells(ofBlock block: Int, since old: DrawnDocument, _ oldBlock: Int) -> [(old: Part, new: Part)]? {
        guard let table = document.table(at: block), let before = old.document.table(at: oldBlock), table.rows.count == before.rows.count,
              table.columnWidths == before.columnWidths, table.rowHeights == before.rowHeights else { return nil }
        var changes: [(old: Part, new: Part)] = [], first = firstParagraphs[block], oldFirst = old.firstParagraphs[oldBlock]
        for (row, cells) in table.rows.enumerated() {
            for (column, cell) in cells.enumerated() {
                let other = before.rows[row][column]
                guard cell.format == other.format else { return nil }
                let own = first..<first + cell.paragraphs.count, others = oldFirst..<oldFirst + other.paragraphs.count
                if cell.paragraphs != other.paragraphs || markers[own] != old.markers[others] {
                    changes.append((.cell(block: oldBlock, row: row, column: column), .cell(block: block, row: row, column: column)))
                }
                (first, oldFirst) = (own.upperBound, others.upperBound)
            }
        }
        return changes
    }

    private func changedBlocks(since old: DrawnDocument) -> [(old: Range<Int>, new: Range<Int>)] {
        let count = document.blocks.count, oldCount = old.document.blocks.count
        func isSame(_ index: Int, _ oldIndex: Int) -> Bool {
            let own = firstParagraphs[index]..<firstParagraphs[index + 1], others = old.firstParagraphs[oldIndex]..<old.firstParagraphs[oldIndex + 1]
            return (index == count - 1) == (oldIndex == oldCount - 1) && markers[own] == old.markers[others]
                && document.blocks[index] == old.document.blocks[oldIndex]
        }
        var start = 0, end = 0
        while start < min(count, oldCount), isSame(start, start) { start += 1 }
        while end < min(count, oldCount) - start, isSame(count - 1 - end, oldCount - 1 - end) { end += 1 }
        // When blocks were added or removed, nobody knows which of them belong together.
        guard count == oldCount else { return [(start..<oldCount - end, start..<count - end)] }
        var changes: [Range<Int>] = []
        for index in start..<count - end where !isSame(index, index) {
            if let last = changes.last, last.upperBound == index { changes[changes.count - 1] = last.lowerBound..<index + 1 } else { changes.append(index..<index + 1) }
        }
        return changes.map { ($0, $0) }
    }
}

/// Turns a document into styled text for the text view.
///
/// Keep one for as long as possible: it remembers fonts and other things that take long to make.
struct DocumentRenderer {
    static let indentWidth: CGFloat = 28
    /// How big superscript and subscript text is, next to normal text.
    static let scriptScale: CGFloat = 0.65

    private final class Memory {
        /// What decides how text looks, apart from its link.
        struct TextLook: Hashable {
            var format: TextFormat
            let style: NamedStyle
            let isFinished: Bool
            let background: DocumentColor?
        }

        var fonts: [FontLook: NSFont] = [:]
        var texts: [TextLook: [NSAttributedString.Key: Any]] = [:]
        var paragraphs: [ParagraphFormat: NSParagraphStyle] = [:]
    }

    private struct FontLook: Hashable {
        let name: String?, size: CGFloat, weight: FontWeight?, isBold: Bool, isItalic: Bool, hasSmallCaps: Bool
    }

    private let memory = Memory()

    func render(_ document: RichDocument) -> NSAttributedString {
        render(document.blocks.indices, of: DrawnDocument(document))
    }

    func render(_ blocks: Range<Int>, of drawn: DrawnDocument) -> NSAttributedString {
        let result = NSMutableAttributedString()
        result.beginEditing()
        for index in blocks { render(index, of: drawn, into: result) }
        result.endEditing()
        return result
    }

    /// The text of one cell, for a table that is already on screen. `textBlock` is what the cell has there. With another
    /// one, the system would lay out all of the table again.
    func render(cell row: Int, _ column: Int, ofBlock block: Int, in textBlock: NSTextTableBlock, of drawn: DrawnDocument) -> NSAttributedString {
        let result = NSMutableAttributedString()
        guard let cell = drawn.document.table(at: block)?.rows[row][column] else { return result }
        for (paragraph, index) in zip(cell.paragraphs, drawn.paragraphs(inCell: row, column, of: block)) {
            render(paragraph, marker: drawn.markers[index], cell: textBlock, background: cell.format.background, endsWithBreak: true, into: result)
        }
        return result
    }

    private func render(_ index: Int, of drawn: DrawnDocument, into result: NSMutableAttributedString) {
        let first = drawn.firstParagraphs[index]
        switch drawn.document.blocks[index] {
        case .paragraph(let paragraph):
            render(paragraph, marker: drawn.markers[first], cell: nil, background: nil, endsWithBreak: index < drawn.document.blocks.count - 1, into: result)
        case .table(let table):
            let textTable = NSTextTable()
            textTable.numberOfColumns = table.columnCount
            textTable.collapsesBorders = true
            textTable.layoutAlgorithm = .fixedLayoutAlgorithm
            textTable.setContentWidth(100, type: .percentageValueType)
            var index = first
            for (row, cells) in table.rows.enumerated() {
                for (column, cell) in cells.enumerated() {
                    let block = textBlock(for: cell.format, in: textTable, row: row, column: column)
                    block.setContentWidth(table.columnWidths[column] * 100, type: .percentageValueType)
                    if table.rowHeights[row] > 0 {
                        // The system ignores `minimumHeight` here. `height` still grows to fit longer text.
                        block.setValue(table.rowHeights[row], type: .absoluteValueType, for: .height)
                    }
                    for paragraph in cell.paragraphs {
                        render(
                            paragraph, marker: drawn.markers[index], cell: block, background: cell.format.background, endsWithBreak: true, into: result
                        )
                        index += 1
                    }
                }
            }
        }
    }

    private func textBlock(for format: CellFormat, in table: NSTextTable, row: Int, column: Int) -> NSTextTableBlock {
        let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        block.setWidth(format.borderWidth, type: .absoluteValueType, for: .border)
        block.setWidth(format.padding, type: .absoluteValueType, for: .padding)
        block.setBorderColor(format.borderColor.map { NSColor($0) } ?? .systemGray)
        block.backgroundColor = format.background.map { NSColor($0) }
        block.verticalAlignment = switch format.verticalAlignment {
        case .top: .topAlignment
        case .middle: .middleAlignment
        case .bottom: .bottomAlignment
        }
        return block
    }

    private func render(
        _ paragraph: Paragraph, marker: ListMarker?, cell: NSTextTableBlock?, background: DocumentColor?, endsWithBreak: Bool,
        into result: NSMutableAttributedString
    ) {
        let shared = paragraphAttributes(paragraph.format, marker: marker, cell: cell)
        func add(_ text: String, _ format: TextFormat) {
            let attributes = textAttributes(format, in: paragraph.format, on: background).merging(shared) { _, new in new }
            result.append(NSAttributedString(string: text, attributes: attributes))
        }
        for run in paragraph.runs { add(run.text, run.format) }
        if endsWithBreak {
            var format = paragraph.runs.last?.format ?? TextFormat()
            format.link = nil
            // A colored line break would fill the rest of the line.
            format.highlight = nil
            add("\n", format)
        }
    }

    /// Every attribute for text typed at the cursor.
    func typingAttributes(
        _ format: TextFormat, in paragraph: ParagraphFormat, cell: CellFormat?, marker: ListMarker?
    ) -> [NSAttributedString.Key: Any] {
        textAttributes(format, in: paragraph, on: cell?.background)
            .merging(paragraphAttributes(paragraph, marker: marker, cell: nil)) { _, new in new }
    }

    private func paragraphAttributes(
        _ format: ParagraphFormat, marker: ListMarker?, cell: NSTextTableBlock?
    ) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraphStyle(format, cell: cell)]
        if let marker {
            let color = format.list?.markerColor.map { NSColor.legible($0) } ?? .textColor
            attributes[.listMarker] = MarkerBox(marker, color: color)
        }
        return attributes
    }

    private func paragraphStyle(_ format: ParagraphFormat, cell: NSTextTableBlock?) -> NSParagraphStyle {
        var look = format
        // These do not change the style.
        look.anchor = nil
        look.list = format.list.map { _ in ListItem(.bulleted) }
        if cell == nil, let known = memory.paragraphs[look] { return known }
        let style = NSMutableParagraphStyle()
        style.alignment = switch format.alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        case .justified: .justified
        case nil: .natural
        }
        let isListItem = format.list != nil
        let indent = CGFloat(format.indent + (isListItem ? 1 : 0)) * Self.indentWidth
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        style.lineHeightMultiple = format.lineSpacing ?? ParagraphFormat.defaultLineSpacing
        style.paragraphSpacingBefore = format.spaceBefore ?? (cell == nil ? format.style.spacing.before : 0)
        style.paragraphSpacing = format.spaceAfter ?? (cell == nil ? (isListItem ? 2 : format.style.spacing.after) : 0)
        style.defaultTabInterval = 36
        style.tabStops = []
        style.headerLevel = format.style.headingLevel ?? 0
        if let cell { style.textBlocks = [cell] }
        let finished = style.copy() as! NSParagraphStyle
        if cell == nil { memory.paragraphs[look] = finished }
        return finished
    }

    private func textAttributes(
        _ direct: TextFormat, in paragraph: ParagraphFormat, on cellBackground: DocumentColor?
    ) -> [NSAttributedString.Key: Any] {
        var look = Memory.TextLook(format: direct, style: paragraph.style, isFinished: paragraph.list?.isChecked == true, background: cellBackground)
        look.format.link = nil
        var attributes = memory.texts[look] ?? {
            let new = attributes(for: look)
            memory.texts[look] = new
            return new
        }()
        if let link = direct.link { attributes[.link] = URL(string: link) ?? link }
        return attributes
    }

    private func attributes(for look: Memory.TextLook) -> [NSAttributedString.Key: Any] {
        let format = look.format.filled(from: look.style.textFormat), isFinished = look.isFinished
        let size = CGFloat(format.fontSize ?? 14)
        let script = format.script ?? .normal
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(format, size: script == .normal ? size : size * Self.scriptScale),
            .foregroundColor: isFinished ? NSColor.secondaryLabelColor : format.color.map { NSColor($0) } ?? .textColor,
        ]
        switch script {
        case .normal: break
        case .superscript: attributes[.baselineOffset] = size * 0.35
        case .subscript: attributes[.baselineOffset] = size * -0.15
        }
        if format.underline == true { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if format.strikethrough == true || isFinished { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let highlight = format.highlight {
            attributes[.backgroundColor] = NSColor(highlight)
        }
        if let background = format.highlight ?? look.background {
            // Highlights and cell colors stay the same in dark mode, so the text on them must too.
            if format.color == nil {
                attributes[.foregroundColor] = NSColor.readable(on: background).withAlphaComponent(isFinished ? 0.6 : 1)
            }
        } else if !isFinished, let color = format.color {
            attributes[.foregroundColor] = NSColor.legible(color)
        }
        if let spacing = format.letterSpacing { attributes[.kern] = spacing }
        return attributes
    }

    /// The weight on the system font's scale, and on the 0 to 15 scale used for font families.
    private static func weight(for format: TextFormat) -> (system: NSFont.Weight, family: Int) {
        let isBold = format.bold == true
        return switch format.fontWeight ?? .regular {
        case .heavy: (.heavy, 11)
        case .black: (.black, 12)
        case .bold: (.bold, 9)
        case _ where isBold: (.bold, 9)
        case .thin: (.thin, 2)
        case .light: (.light, 3)
        case .regular: (.regular, 5)
        case .medium: (.medium, 6)
        case .semibold: (.semibold, 8)
        }
    }

    private func font(_ format: TextFormat, size: CGFloat) -> NSFont {
        let look = FontLook(
            name: format.fontName, size: size, weight: format.fontWeight, isBold: format.bold == true, isItalic: format.italic == true,
            hasSmallCaps: format.smallCaps == true
        )
        if let known = memory.fonts[look] { return known }
        let new = makeFont(format, size: size)
        memory.fonts[look] = new
        return new
    }

    private func makeFont(_ format: TextFormat, size: CGFloat) -> NSFont {
        let weight = Self.weight(for: format)
        let base = format.fontName.flatMap {
            NSFontManager.shared.font(withFamily: $0, traits: [], weight: weight.family, size: size)
        } ?? .systemFont(ofSize: size, weight: weight.system)
        var traits = base.fontDescriptor.symbolicTraits
        if format.bold == true, !traits.contains(.bold) { traits.insert(.bold) }
        if format.italic == true { traits.insert(.italic) }
        var descriptor = base.fontDescriptor.withSymbolicTraits(traits)
        if format.smallCaps == true {
            descriptor = descriptor.addingAttributes([.featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kLowerCaseType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kLowerCaseSmallCapsSelector,
            ]]])
        }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

extension NSFont {
    /// The weight in a document that looks like this font. `nil` for regular text.
    var documentWeight: FontWeight? {
        let traits = fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
        return switch traits?[.weight] as? Double ?? 0 {
        case ..<(-0.5): .thin
        case ..<(-0.2): .light
        case ..<0.15: nil
        case ..<0.27: .medium
        case ..<0.35: .semibold
        case ..<0.5: .bold
        case ..<0.6: .heavy
        default: .black
        }
    }
}
