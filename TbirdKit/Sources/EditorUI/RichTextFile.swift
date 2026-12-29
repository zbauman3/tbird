import AppKit
import EditorCore

/// Rich text (.rtf), for files and for copying to and from other apps.
public enum RichTextFile {
    public static let converter = DocumentConverter(
        title: "Rich Text",
        typeIdentifier: "public.rtf",
        fileExtension: "rtf",
        read: { data in
            guard let text = NSAttributedString(rtf: data, documentAttributes: nil) else { throw CocoaError(.fileReadCorruptFile) }
            return document(from: text)
        },
        write: { document in
            guard let data = data(for: document) else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
    )

    // MARK: Writing

    static func data(for document: RichDocument) -> Data? {
        let text = NSMutableAttributedString(attributedString: DocumentRenderer().render(document))
        // Files have no dark mode, so colors are the ones from light mode.
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { prepare(text) }
        return text.rtf(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// Replaces what only tbird understands with its standard form.
    private static func prepare(_ text: NSMutableAttributedString) {
        var standIns: [NSFont: NSFont?] = [:]
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            for key in [NSAttributedString.Key.foregroundColor, .backgroundColor] {
                if let color = (attributes[key] as? NSColor)?.usingColorSpace(.sRGB) { text.addAttribute(key, value: color, range: range) }
            }
            // The system font cannot leave the Mac. Its stand-in has no semibold, and would look too light.
            if let font = attributes[.font] as? NSFont {
                let standIn = standIns[font] ?? {
                    let needsOne = font.familyName?.hasPrefix(".") == true && font.documentWeight == .semibold
                    let new = needsOne ? NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.bold), size: font.pointSize) : nil
                    standIns[font] = .some(new)
                    return new
                }()
                if let standIn { text.addAttribute(.font, value: standIn, range: range) }
            }
            if let offset = attributes[.baselineOffset] as? CGFloat, let font = attributes[.font] as? NSFont {
                text.removeAttribute(.baselineOffset, range: range)
                text.addAttribute(.superscript, value: offset > 0 ? 1 : -1, range: range)
                text.addAttribute(.font, value: NSFont(descriptor: font.fontDescriptor, size: font.pointSize / DocumentRenderer.scriptScale) ?? font, range: range)
            }
            if attributes[.link] is String || (attributes[.link] as? URL)?.scheme == nil { text.removeAttribute(.link, range: range) }
        }
        // Markers are drawn in tbird, but have to be typed text here.
        var lists = NestedLists(), insertions: [(Int, NSAttributedString)] = []
        let string = text.string as NSString
        var position = 0
        while position < string.length {
            let range = string.paragraphRange(for: NSRange(location: position, length: 0))
            position = NSMaxRange(range)
            var attributes = text.attributes(at: range.location, effectiveRange: nil)
            guard let box = attributes[.listMarker] as? MarkerBox,
                  let style = (attributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else {
                lists = NestedLists()
                continue
            }
            let level = max(Int((style.headIndent / DocumentRenderer.indentWidth).rounded()) - 1, 0)
            style.textLists = lists.add(box.marker, at: level)
            style.firstLineHeadIndent = 0
            style.tabStops = [
                NSTextTab(textAlignment: .left, location: style.headIndent - 20), NSTextTab(textAlignment: .left, location: style.headIndent),
            ]
            text.addAttribute(.paragraphStyle, value: style, range: range)
            attributes[.paragraphStyle] = style
            attributes[.link] = nil
            attributes[.strikethroughStyle] = nil
            attributes[.foregroundColor] = box.color.usingColorSpace(.sRGB) ?? box.color
            insertions.append((range.location, NSAttributedString(string: "\t\(box.marker.text)\t", attributes: attributes)))
        }
        for (position, marker) in insertions.reversed() { text.insert(marker, at: position) }
    }

    /// The lists around each item. In a file, a list has a single kind of marker for each level, and all
    /// items with the same outer list are in one list. So another kind of marker needs new outer lists, too.
    private struct NestedLists {
        private var lists: [NSTextList] = []
        /// The kinds of markers that the outermost list has by now.
        private var formats: [Int: NSTextList.MarkerFormat] = [:]
        /// The last number at each level, so that new lists go on from there.
        private var numbers: [Int: Int] = [:]

        mutating func add(_ marker: ListMarker, at level: Int) -> [NSTextList] {
            let format = RichTextFile.listFormat(marker)
            lists = Array(lists.prefix(level + 1))
            numbers = numbers.filter { $0.key <= level }
            if formats[level] ?? format != format {
                formats = [:]
                lists = lists.prefix(level).enumerated().map { list($1.markerFormat, at: $0) }
            }
            while lists.count < level { lists.append(list(formats[lists.count] ?? .disc, at: lists.count)) }
            if case .number(let number, _) = marker { numbers[level] = number - 1 }
            if lists.count == level { lists.append(list(format, at: level)) }
            numbers[level, default: 0] += 1
            return lists
        }

        private mutating func list(_ format: NSTextList.MarkerFormat, at level: Int) -> NSTextList {
            formats[level] = format
            return NSTextList(markerFormat: format, startingItemNumber: (numbers[level] ?? 0) + 1)
        }
    }

    private static func listFormat(_ marker: ListMarker) -> NSTextList.MarkerFormat {
        switch marker {
        case .checkbox(let isChecked): isChecked ? .check : .box
        case .bullet(let level): [.disc, .circle, .square][level % 3]
        case .number(_, let level): [.init("{decimal}."), .init("{lower-alpha}."), .init("{lower-roman}.")][level % 3]
        }
    }

    // MARK: Reading

    static func document(from text: NSAttributedString) -> ImportedDocument {
        var leftOut: [LeftOutItem] = [], blocks: [Block] = []
        var table: (source: NSTextTable, cells: [[Int]: (paragraphs: [Paragraph], block: NSTextTableBlock)])?
        func finishTable() {
            guard let (source, cells) = table else { return }
            table = nil
            let rows = (cells.keys.map { $0[0] }.max() ?? 0) + 1
            let columns = max((cells.keys.map { $0[1] }.max() ?? 0) + 1, min(source.numberOfColumns, 64))
            blocks.append(.table(Table(cells: (0..<rows).map { row in
                (0..<columns).map { column in cells[[row, column]].map { Cell($0.paragraphs, format: cellFormat($0.block)) } ?? Cell() }
            })))
        }
        let string = text.string as NSString
        var position = 0
        while position < string.length {
            let range = string.paragraphRange(for: NSRange(location: position, length: 0))
            position = NSMaxRange(range)
            let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle ?? .default
            let cell = style.textBlocks.first as? NSTextTableBlock
            let paragraphs = paragraphs(text.attributedSubstring(from: range), style, isInTable: cell != nil, &leftOut)
            guard let cell, cell.startingRow >= 0, cell.startingRow < 10_000, cell.startingColumn >= 0, cell.startingColumn < 64 else {
                finishTable()
                blocks += paragraphs.map { .paragraph($0) }
                continue
            }
            if table?.source !== cell.table { finishTable() }
            if table == nil { table = (cell.table, [:]) }
            if cell.rowSpan > 1 || cell.columnSpan > 1, table?.cells[[cell.startingRow, cell.startingColumn]] == nil {
                leftOut.add("Merged cells", note: "They were split into separate cells. Their text is in the first one.")
            }
            table?.cells[[cell.startingRow, cell.startingColumn], default: ([], cell)].paragraphs += paragraphs
        }
        finishTable()
        return ImportedDocument(RichDocument(blocks), leftOut: leftOut)
    }

    /// Several if there are line breaks inside.
    private static func paragraphs(
        _ text: NSAttributedString, _ style: NSParagraphStyle, isInTable: Bool, _ leftOut: inout [LeftOutItem]
    ) -> [Paragraph] {
        var format = ParagraphFormat()
        let indent = style.headIndent / DocumentRenderer.indentWidth
        format.indent = min(max(Int(indent.rounded()), 0), ParagraphFormat.maximumIndent)
        format.alignment = switch style.alignment {
        case .center: .center
        case .right: .right
        case .justified: .justified
        default: nil
        }
        let line = style.lineHeightMultiple == 0 ? 1 : style.lineHeightMultiple
        format.lineSpacing = abs(line - ParagraphFormat.defaultLineSpacing) < 0.01 ? nil : min(max(line, 0.5), 10)
        // When it reads the file, the system takes the marker out of the text.
        if let list = style.textLists.last {
            let kind: ListKind = switch list.markerFormat {
            case .box, .check: .checklist
            case .disc, .circle, .square, .diamond, .hyphen: .bulleted
            default: .numbered
            }
            format.list = ListItem(kind, isChecked: list.markerFormat == .check)
            format.indent = min(style.textLists.count - 1, ParagraphFormat.maximumIndent)
        }
        let usual = isInTable ? (before: 0, after: 0) : format.list == nil ? NamedStyle.normal.spacing : (before: 0, after: 2)
        format.spaceBefore = style.paragraphSpacingBefore == usual.before ? nil : style.paragraphSpacingBefore
        format.spaceAfter = style.paragraphSpacing == usual.after ? nil : style.paragraphSpacing

        var runs: [Run] = []
        text.enumerateAttributes(in: innerRange(of: text.string as NSString)) { attributes, range, _ in
            if attributes[.attachment] != nil { return leftOut.add("Images") }
            let part = (text.string as NSString).substring(with: range)
            runs.append(Run(part, textFormat(attributes, isChecked: format.list?.isChecked == true)))
        }
        return runs.lines.enumerated().map { Paragraph($1, format: $0 == 0 ? format : format.forLaterLines) }
    }

    /// A paragraph without the break after it, and without page breaks at its edges, which add no line.
    private static func innerRange(of paragraph: NSString) -> NSRange {
        let pageBreak: unichar = 0xC
        var start = 0, end = 0
        paragraph.getParagraphStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: 0, length: 0))
        while start < end, paragraph.character(at: start) == pageBreak { start += 1 }
        while start < end, paragraph.character(at: end - 1) == pageBreak { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func textFormat(_ attributes: [NSAttributedString.Key: Any], isChecked: Bool) -> TextFormat {
        var format = TextFormat()
        if let font = attributes[.font] as? NSFont {
            let traits = font.fontDescriptor.symbolicTraits
            format.fontWeight = font.documentWeight
            if format.fontWeight == .bold || format.fontWeight == nil && traits.contains(.bold) {
                format.fontWeight = nil
                format.bold = true
            }
            if traits.contains(.italic) { format.italic = true }
            // System fonts have private names that start with a period.
            if let family = font.familyName, !family.hasPrefix(".") { format.fontName = family }
            if font.pointSize != NamedStyle.normal.textFormat.fontSize { TextFormatChange.fontSize(font.pointSize).apply(to: &format) }
        }
        if attributes[.underlineStyle] as? Int ?? 0 != 0, attributes[.link] == nil { format.underline = true }
        if attributes[.strikethroughStyle] as? Int ?? 0 != 0, !isChecked { format.strikethrough = true }
        let raised = attributes[.superscript] as? Double ?? attributes[.baselineOffset] as? Double ?? 0
        if raised != 0 { format.script = raised > 0 ? .superscript : .subscript }
        if let spacing = attributes[.kern] as? Double, spacing != 0 { format.letterSpacing = spacing }
        if let link = attributes[.link] {
            format.link = LinkAddress.completed((link as? URL)?.absoluteString ?? link as? String ?? "")
        } else if !isChecked {
            // Black is the usual color on paper. Keeping it would override dark mode.
            format.color = color(attributes[.foregroundColor]).flatMap { $0 == DocumentColor(red: 0, green: 0, blue: 0) ? nil : $0 }
        }
        format.highlight = color(attributes[.backgroundColor]).flatMap { $0 == DocumentColor(red: 1, green: 1, blue: 1) ? nil : $0 }
        return format
    }

    private static func cellFormat(_ block: NSTextTableBlock) -> CellFormat {
        var format = CellFormat()
        format.background = color(block.backgroundColor)
        format.borderWidth = min(max(block.width(for: .border, edge: .minY), 0), 20)
        format.padding = min(max(block.width(for: .padding, edge: .minX), 0), 72)
        format.borderColor = color(block.borderColor(for: .minY)).flatMap { $0 == DocumentColor(red: 0, green: 0, blue: 0) ? nil : $0 }
        format.verticalAlignment = switch block.verticalAlignment {
        case .middleAlignment: .middle
        case .bottomAlignment: .bottom
        default: .top
        }
        return format
    }

    private static func color(_ value: Any?) -> DocumentColor? {
        guard let color = (value as? NSColor)?.usingColorSpace(.sRGB), color.alphaComponent > 0 else { return nil }
        return DocumentColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }
}
