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

/// Turns a document into styled text for the text view.
struct DocumentRenderer {
    static let indentWidth: CGFloat = 28
    /// How big superscript and subscript text is, next to normal text.
    static let scriptScale: CGFloat = 0.65

    /// What one block looks like. Two equal values draw the same, so only changed blocks are redrawn.
    struct RenderedBlock: Hashable {
        let block: Block
        let markers: [ListMarker?]
        let isLast: Bool

        var length: Int {
            let paragraphs: [Paragraph] = switch block {
            case .paragraph(let paragraph): [paragraph]
            case .table(let table): table.rows.joined().flatMap(\.paragraphs)
            }
            return paragraphs.reduce(0) { $0 + $1.length + 1 } - (isLast ? 1 : 0)
        }
    }

    func blocks(of document: RichDocument) -> [RenderedBlock] {
        let paragraphs = document.paragraphs
        var markers: [Int: [ListMarker?]] = [:]
        for (item, marker) in zip(paragraphs, RichDocument.listMarkers(for: paragraphs)) {
            markers[item.location.block, default: []].append(marker)
        }
        return document.blocks.enumerated().map { index, block in
            RenderedBlock(block: block, markers: markers[index] ?? [], isLast: index == document.blocks.count - 1)
        }
    }

    func render(_ rendered: RenderedBlock) -> NSAttributedString {
        switch rendered.block {
        case .paragraph(let paragraph):
            return render(paragraph, marker: rendered.markers[0], cell: nil, background: nil, endsWithBreak: !rendered.isLast)
        case .table(let table):
            let result = NSMutableAttributedString()
            let textTable = NSTextTable()
            textTable.numberOfColumns = table.columnCount
            textTable.collapsesBorders = true
            textTable.layoutAlgorithm = .fixedLayoutAlgorithm
            textTable.setContentWidth(100, type: .percentageValueType)
            var index = 0
            for (row, cells) in table.rows.enumerated() {
                for (column, cell) in cells.enumerated() {
                    let block = textBlock(for: cell.format, in: textTable, row: row, column: column)
                    block.setContentWidth(table.columnWidths[column] * 100, type: .percentageValueType)
                    if table.rowHeights[row] > 0 {
                        // The system ignores `minimumHeight` here. `height` still grows to fit longer text.
                        block.setValue(table.rowHeights[row], type: .absoluteValueType, for: .height)
                    }
                    for paragraph in cell.paragraphs {
                        result.append(render(
                            paragraph, marker: rendered.markers[index], cell: block,
                            background: cell.format.background, endsWithBreak: true
                        ))
                        index += 1
                    }
                }
            }
            return result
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
        _ paragraph: Paragraph, marker: ListMarker?, cell: NSTextTableBlock?, background: DocumentColor?, endsWithBreak: Bool
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in paragraph.runs {
            result.append(NSAttributedString(string: run.text, attributes: textAttributes(run.format, in: paragraph.format, on: background)))
        }
        if endsWithBreak {
            var format = paragraph.runs.last?.format ?? TextFormat()
            format.link = nil
            // A colored line break would fill the rest of the line.
            format.highlight = nil
            result.append(NSAttributedString(string: "\n", attributes: textAttributes(format, in: paragraph.format, on: background)))
        }
        let whole = NSRange(location: 0, length: result.length)
        result.addAttributes(paragraphAttributes(paragraph.format, marker: marker, cell: cell), range: whole)
        return result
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
        var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: style]
        if let marker {
            let color = format.list?.markerColor.map { NSColor.legible($0) } ?? .textColor
            attributes[.listMarker] = MarkerBox(marker, color: color)
        }
        return attributes
    }

    private func textAttributes(
        _ direct: TextFormat, in paragraph: ParagraphFormat, on cellBackground: DocumentColor?
    ) -> [NSAttributedString.Key: Any] {
        let format = direct.filled(from: paragraph.style.textFormat)
        let size = CGFloat(format.fontSize ?? 14)
        let script = format.script ?? .normal
        let isFinished = paragraph.list?.isChecked == true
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
        if let background = format.highlight ?? cellBackground {
            // Highlights and cell colors stay the same in dark mode, so the text on them must too.
            if format.color == nil {
                attributes[.foregroundColor] = NSColor.readable(on: background).withAlphaComponent(isFinished ? 0.6 : 1)
            }
        } else if !isFinished, let color = format.color {
            attributes[.foregroundColor] = NSColor.legible(color)
        }
        if let spacing = format.letterSpacing { attributes[.kern] = spacing }
        if let link = format.link { attributes[.link] = URL(string: link) ?? link }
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
