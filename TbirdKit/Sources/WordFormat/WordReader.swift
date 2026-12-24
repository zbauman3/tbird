import EditorCore
import Foundation

/// Turns the parts of a Word file into a document.
///
/// The text keeps the look it has in Word. Where that matches tbird's own style, no formatting is
/// stored, so later style changes still apply.
struct WordReader {
    private let body: Element
    private let archive: ZipArchive
    private let styles: WordStyles
    private let lists: WordLists
    private let relationships: [String: Element]
    private var leftOut: [LeftOutItem] = []
    /// Bookmark names that links in the document point to.
    private var linkedNames: Set<String> = []
    /// The anchor of the paragraph that holds each bookmark.
    private var anchors: [String: String] = [:]
    private var endedLists: Set<String> = []
    private var currentList: String?

    /// Where the reader is inside a paragraph.
    private struct Position {
        var paragraphs: [[Run]] = [[]]
        var style: WordStyles.Style?
        var link: String?
        /// Fields such as links and page numbers, innermost last.
        var fields: [Field] = []
        var checkbox: Bool?
        var names: [String] = []

        struct Field {
            var instruction = ""
            var isShowingResult = false
            var link: String?
        }
    }

    init(_ archive: ZipArchive) throws {
        self.archive = archive
        guard let data = try archive.data("word/document.xml"), let root = Element.parse(data), let body = root["w:body"] else {
            throw WordFile.ReadError.damaged
        }
        self.body = body
        func part(_ name: String) throws -> Element? { try archive.data("word/\(name).xml").flatMap(Element.parse) }
        styles = WordStyles(try part("styles"), theme: try part("theme/theme1"))
        lists = WordLists(try part("numbering"))
        let links = try archive.data("word/_rels/document.xml.rels").flatMap(Element.parse)?.children ?? []
        relationships = Dictionary(links.compactMap { link in link.attributes["Id"].map { ($0, link) } }) { first, _ in first }
    }

    mutating func read() throws -> ImportedDocument {
        findLinkedNames(in: body)
        var blocks = blocks(in: body)
        let sections = Self.sections(in: body)
        for (kind, title) in [("w:headerReference", "Headers"), ("w:footerReference", "Footers")] {
            let references = sections.flatMap { $0.all(kind) }
            let hasText = try references.contains { reference in
                guard let target = target(reference.attributes["r:id"]), let data = try archive.data("word/" + target) else { return false }
                return Element.parse(data).map { $0.contains("w:t") || $0.contains("w:drawing") || $0.contains("w:pict") } ?? false
            }
            if hasText { leftOut.add(title) }
        }
        if sections.contains(where: { Int($0["w:cols"]?.attributes["w:num"] ?? "") ?? 1 > 1 }) {
            leftOut.add("Columns", note: "The text was kept in one column.")
        }
        blocks = blocks.map(resolvingLinks)
        return ImportedDocument(RichDocument(blocks), leftOut: leftOut)
    }

    private static func sections(in element: Element) -> [Element] {
        element.children.flatMap { child -> [Element] in
            switch child.name {
            case "w:sectPr": [child]
            case "w:p": child["w:pPr"]?.all("w:sectPr") ?? []
            default: []
            }
        }
    }

    private func target(_ id: String?) -> String? { id.flatMap { relationships[$0]?.attributes["Target"] } }

    // MARK: Links inside the document

    private mutating func findLinkedNames(in element: Element) {
        if element.name == "w:hyperlink", let name = element.attributes["w:anchor"] { linkedNames.insert(name) }
        if element.name == "w:instrText", let name = Self.hyperlink(element.text), name.hasPrefix("#") {
            linkedNames.insert(String(name.dropFirst()))
        }
        for child in element.children { findLinkedNames(in: child) }
    }

    private func resolvingLinks(_ block: Block) -> Block {
        func resolve(_ paragraph: Paragraph) -> Paragraph {
            Paragraph(paragraph.runs.map { run in
                var run = run
                if let link = run.format.link, link.hasPrefix("#") {
                    run.format.link = anchors[String(link.dropFirst())].map { "#" + $0 }
                }
                return run
            }, format: paragraph.format)
        }
        switch block {
        case .paragraph(let paragraph): return .paragraph(resolve(paragraph))
        case .table(let table):
            return .table(Table(
                cells: table.rows.map { $0.map { Cell($0.paragraphs.map(resolve), format: $0.format) } },
                columnWidths: table.columnWidths, rowHeights: table.rowHeights
            ))
        }
    }

    /// The address in a field such as `HYPERLINK "https://example.com" \\l "part"`.
    private static func hyperlink(_ instruction: String) -> String? {
        let words = instruction.trimmingCharacters(in: .whitespaces)
        guard words.uppercased().hasPrefix("HYPERLINK") else { return nil }
        let quoted = words.components(separatedBy: "\"")
        guard quoted.count > 1 else { return nil }
        return words.dropFirst(9).trimmingCharacters(in: .whitespaces).hasPrefix("\\l") ? "#" + quoted[1] : quoted[1]
    }

    // MARK: Blocks

    private mutating func blocks(in element: Element, table: CellContext? = nil) -> [Block] {
        var result: [Block] = []
        for child in element.children {
            switch child.name {
            case "w:p": result += paragraphs(from: child, table: table).map { .paragraph($0) }
            case "w:tbl": result.append(.table(self.table(from: child)))
            case "w:sdt":
                if child["w:sdtPr"]?.first("w:docPartGallery")?.value == "Table of Contents" {
                    leftOut.add("Table of contents", note: "The outline beside the document does the same job.")
                } else if let content = child["w:sdtContent"] {
                    result += blocks(in: content, table: table)
                }
            case "w:ins", "w:moveTo", "w:customXml", "w:smartTag": result += blocks(in: child, table: table)
            case "mc:AlternateContent":
                if let choice = child["mc:Choice"] ?? child["mc:Fallback"] { result += blocks(in: choice, table: table) }
            case "m:oMathPara", "m:oMath": leftOut.add("Equations")
            default: break
            }
        }
        return result
    }

    private struct CellContext {
        var text = TextFormat()
    }

    private mutating func paragraphs(from element: Element, table: CellContext?) -> [Paragraph] {
        let properties = element["w:pPr"]
        let style = styles.style(properties?["w:pStyle"]?.value) ?? styles.standard
        if style.name.hasPrefix("toc ") {
            if !leftOut.contains(where: { $0.name == "Table of contents" }) {
                leftOut.add("Table of contents", note: "The outline beside the document does the same job.")
            }
            return []
        }
        var layout = style.layout
        layout.read(properties)
        if layout.startsPage { leftOut.add("Page breaks") }
        if layout.firstLine > 0 { leftOut.add("First-line indents", note: "The text was kept.") }
        if properties?["w:pBdr"]?.children.contains(where: { !["nil", "none"].contains($0.value) }) == true {
            leftOut.add("Lines and borders around text", note: "The text was kept.")
        }
        if DocumentColor(hex: properties?["w:shd"]?.attributes["w:fill"]) != nil {
            leftOut.add("Shading behind paragraphs", note: "The text was kept.")
        }

        var position = Position()
        position.style = style
        var base = table?.text ?? TextFormat()
        base = style.text.filled(from: base).filled(from: styles.defaultText)
        read(element.children, into: &position, base: base)

        var format = ParagraphFormat(style: style.named)
        format.alignment = layout.alignment == .left ? nil : layout.alignment
        let size = base.fontSize ?? 12
        let line = layout.lineSpacing(fontSize: size) ?? 1
        format.lineSpacing = abs(line - ParagraphFormat.defaultLineSpacing) < 0.01 ? nil : min(max(line, 0.5), 10)
        let spacing = style.named.spacing
        let before = layout.ignoresSpacing ? 0 : layout.before ?? 0, after = layout.ignoresSpacing ? 0 : layout.after ?? 0
        format.spaceBefore = before == spacing.before ? nil : before
        format.spaceAfter = after == spacing.after ? nil : after

        var number = "none"
        if let id = layout.listID, let level = lists.level(layout.listLevel, of: id) {
            if style.named.headingLevel != nil {
                leftOut.add("Heading numbers", note: "The headings were kept.")
            } else {
                var marker = styles.text(level.properties)
                if marker.color == nil { marker = styles.text(properties?["w:rPr"]) }
                format.list = ListItem(level.kind, isChecked: level.isChecked, markerColor: marker.color)
                format.indent = min(layout.listLevel, ParagraphFormat.maximumIndent)
                if level.kind == .numbered { number = id }
            }
        }
        if let isChecked = position.checkbox {
            let color = format.list?.markerColor ?? styles.text(properties?["w:rPr"]).color
            // A list item starts one indent in, to leave room for its marker.
            if format.list == nil { format.indent = Self.indentLevel(layout.left - indentTwips) }
            format.list = ListItem(.checklist, isChecked: isChecked, markerColor: color)
            Self.removeLeadingSpace(from: &position.paragraphs[0])
        }
        if format.list == nil { format.indent = Self.indentLevel(layout.left) }
        noteList(number, isInList: format.list != nil)

        let linked = position.names.filter(linkedNames.contains)
        if let first = linked.first {
            format.anchor = first
            for name in linked { anchors[name] = first }
        }
        let standard = style.named.textFormat
        return position.paragraphs.enumerated().map { index, runs in
            var format = format
            if index > 0 { format.anchor = nil }
            return Paragraph(runs.map { Run($0.text, Self.differences($0.format, from: standard)) }, format: format)
        }
    }

    /// tbird starts numbering again after other text. Word can carry on, so point that out.
    private mutating func noteList(_ id: String, isInList: Bool) {
        if id != "none" {
            if endedLists.contains(id) {
                leftOut.add("Numbering that continues after other text", note: "These lists start again from 1.")
                endedLists.remove(id)
            }
            currentList = id
        } else if !isInList, let ended = currentList {
            endedLists.insert(ended)
            currentList = nil
        }
    }

    private static func indentLevel(_ twips: Double) -> Int {
        Int(min(max((twips / indentTwips).rounded(), 0), Double(ParagraphFormat.maximumIndent)))
    }

    private static func removeLeadingSpace(from runs: inout [Run]) {
        guard let first = runs.first, let character = first.text.first, character.isWhitespace else { return }
        runs[0].text.removeFirst()
    }

    /// Leaves out every value the tbird style already has.
    private static func differences(_ format: TextFormat, from standard: TextFormat) -> TextFormat {
        var result = TextFormat()
        func value<T: Equatable>(_ path: KeyPath<TextFormat, T?>, _ usual: T) -> T? {
            let value = format[keyPath: path] ?? usual
            return value == standard[keyPath: path] ?? usual ? nil : value
        }
        result.bold = value(\.bold, false)
        result.italic = value(\.italic, false)
        result.underline = value(\.underline, false)
        result.strikethrough = value(\.strikethrough, false)
        result.smallCaps = value(\.smallCaps, false)
        result.script = value(\.script, .normal)
        result.fontSize = value(\.fontSize, 10)
        result.letterSpacing = value(\.letterSpacing, 0)
        result.fontName = format.fontName
        // Word stores colors less exactly, so compare them the way it does.
        result.color = format.color?.hex == standard.color?.hex ? nil : format.color
        result.highlight = format.highlight
        result.link = format.link
        return result
    }

    // MARK: Text

    private mutating func read(_ elements: [Element], into position: inout Position, base: TextFormat) {
        for element in elements {
            switch element.name {
            case "w:r": readRun(element, into: &position, base: base)
            case "w:hyperlink":
                let outer = position.link
                if let name = element.attributes["w:anchor"], element.attributes["r:id"] == nil {
                    position.link = "#" + name
                } else {
                    position.link = target(element.attributes["r:id"]).flatMap(LinkAddress.completed)
                }
                read(element.children, into: &position, base: base)
                position.link = outer
            case "w:ins", "w:moveTo":
                noteTrackedChange()
                read(element.children, into: &position, base: base)
            case "w:del", "w:moveFrom": noteTrackedChange()
            case "w:sdt":
                if let checkbox = element["w:sdtPr"]?["w14:checkbox"], position.paragraphs == [[]], position.checkbox == nil {
                    position.checkbox = ["1", "true"].contains(checkbox["w14:checked"]?.attributes["w14:val"])
                } else {
                    read(element["w:sdtContent"]?.children ?? [], into: &position, base: base)
                }
            case "w:smartTag", "w:customXml", "w:fldSimple", "w:dir", "w:bdo": read(element.children, into: &position, base: base)
            case "mc:AlternateContent": read((element["mc:Choice"] ?? element["mc:Fallback"])?.children ?? [], into: &position, base: base)
            case "w:bookmarkStart": element.attributes["w:name"].map { position.names.append($0) }
            case "m:oMath", "m:oMathPara": leftOut.add("Equations")
            default: break
            }
        }
    }

    private mutating func noteTrackedChange() {
        leftOut.add("Tracked changes", note: "The latest version of the text was kept, as if every change was accepted.")
    }

    private mutating func readRun(_ run: Element, into position: inout Position, base: TextFormat) {
        let properties = run["w:rPr"]
        if properties?["w:vanish"].map(WordStyles.isOn) == true {
            if run.contains("w:t") { leftOut.add("Hidden text") }
            return
        }
        var format = styles.text(properties).filled(from: styles.style(properties?["w:rStyle"]?.value)?.text ?? TextFormat()).filled(from: base)
        if let link = position.link ?? position.fields.last(where: { $0.isShowingResult })?.link {
            format.link = link
            // Links have their own look in tbird.
            format.color = nil
            format.underline = nil
        }
        let isInCapitals = (properties?["w:caps"]).map(WordStyles.isOn) ?? position.style?.isInCapitals ?? false
        for child in run.children { readContent(child, into: &position, format: format, isInCapitals: isInCapitals) }
    }

    private mutating func readContent(_ child: Element, into position: inout Position, format: TextFormat, isInCapitals: Bool) {
        func add(_ text: String, to position: inout Position) {
            // Text between a field's start and its result is an instruction, not content.
            if position.fields.contains(where: { !$0.isShowingResult }) { return }
            let clean = String(text.map { $0.isNewline ? " " : $0 })
            position.paragraphs[position.paragraphs.count - 1].append(Run(isInCapitals ? clean.uppercased() : clean, format))
        }
        switch child.name {
        case "w:t": add(child.text, to: &position)
        case "w:tab", "w:ptab": add("\t", to: &position)
        case "w:noBreakHyphen": add("\u{2011}", to: &position)
        case "w:softHyphen": add("\u{AD}", to: &position)
        case "w:cr": position.paragraphs.append([])
        case "w:br":
            switch child.attributes["w:type"] {
            case "page": leftOut.add("Page breaks")
            case "column": leftOut.add("Column breaks")
            default: position.paragraphs.append([])
            }
        case "w:sym": leftOut.add("Symbols from special fonts")
        case "w:footnoteReference": leftOut.add("Footnotes")
        case "w:endnoteReference": leftOut.add("Endnotes")
        case "w:commentReference": leftOut.add("Comments")
        case "w:object": leftOut.add("Embedded files")
        case "w:drawing", "w:pict": noteDrawing(child)
        case "mc:AlternateContent":
            for inner in (child["mc:Choice"] ?? child["mc:Fallback"])?.children ?? [] {
                readContent(inner, into: &position, format: format, isInCapitals: isInCapitals)
            }
        case "w:fldChar":
            switch child.attributes["w:fldCharType"] {
            case "begin": position.fields.append(.init())
            case "separate":
                guard let field = position.fields.last else { break }
                position.fields[position.fields.count - 1].isShowingResult = true
                position.fields[position.fields.count - 1].link = Self.hyperlink(field.instruction).flatMap(LinkAddress.completed)
            case "end": _ = position.fields.popLast()
            default: break
            }
        case "w:instrText":
            if !position.fields.isEmpty { position.fields[position.fields.count - 1].instruction += child.text }
        default: break
        }
    }

    private mutating func noteDrawing(_ element: Element) {
        if element.contains("w:txbxContent") {
            leftOut.add("Text boxes", note: "Their text was not kept.")
        } else if element.contains("c:chart") {
            leftOut.add("Charts")
        } else if element.contains("pic:pic") || element.contains("v:imagedata") {
            leftOut.add("Images")
        } else if element.first("v:rect")?.attributes["o:hr"] != nil {
            leftOut.add("Horizontal lines")
        } else {
            leftOut.add("Drawings")
        }
    }

    // MARK: Tables

    private mutating func table(from element: Element) -> Table {
        let properties = element["w:tblPr"]
        let style = styles.style(properties?["w:tblStyle"]?.value)
        let look = properties?["w:tblLook"]?.attributes ?? [:]
        let flags = Int(look["w:val"] ?? "", radix: 16) ?? 0
        func isSet(_ name: String, _ flag: Int) -> Bool { look[name].map { $0 == "1" || $0 == "true" } ?? (flags & flag != 0) }
        let hasHeader = isSet("w:firstRow", 0x20), hasBands = !isSet("w:noHBand", 0x200)
        let borders = [properties?["w:tblBorders"], style?.table?["w:tblPr"]?["w:tblBorders"]].compactMap { $0 }
        let margins = properties?["w:tblCellMar"]

        var rows: [[Cell]] = [], heights: [Double] = []
        for row in Self.unwrapped(element, "w:tr") {
            let index = rows.count
            // Later entries win, as in Word.
            var looks: [Element] = style?.table.map { [$0] } ?? []
            if hasBands, let band = style?.conditions[(index + (hasHeader ? 1 : 0)) % 2 == 0 ? "band1Horz" : "band2Horz"] { looks.append(band) }
            if hasHeader, index == 0, let header = style?.conditions["firstRow"] { looks.append(header) }
            var context = CellContext()
            for look in looks { context.text = styles.text(look["w:rPr"]).filled(from: context.text) }

            var cells = Array(repeating: Cell(), count: Self.count(row["w:trPr"]?["w:gridBefore"]))
            for cell in Self.unwrapped(row, "w:tc") {
                let details = cell["w:tcPr"]
                var format = CellFormat()
                for look in looks { read(look["w:tcPr"], into: &format) }
                read(borders: borders, sides: ["w:insideH", "w:top", "w:left", "w:insideV", "w:bottom"], into: &format)
                read(details, into: &format)
                if let margin = Self.margin(details?["w:tcMar"]) ?? Self.margin(margins) { format.padding = margin }

                let merge = details?["w:vMerge"], span = max(Self.count(details?["w:gridSpan"]), 1)
                if span > 1 || merge?.value == "restart" {
                    leftOut.add("Merged cells", note: "They were split into separate cells. Their text is in the first one.")
                }
                let inside = blocks(in: cell, table: context).flatMap { block -> [Paragraph] in
                    switch block {
                    case .paragraph(let paragraph): return [paragraph]
                    case .table(let table):
                        leftOut.add("Tables inside tables", note: "Their text was kept.")
                        return table.rows.flatMap { $0.flatMap(\.paragraphs) }
                    }
                }
                cells.append(Cell(inside, format: format))
                cells += Array(repeating: Cell(format: format), count: span - 1)
            }
            rows.append(cells)
            heights.append((Double(row["w:trPr"]?["w:trHeight"]?.value ?? "") ?? 0) / twipsPerPoint)
        }
        let columns = rows.map(\.count).max() ?? 1
        let widths = element["w:tblGrid"]?.all("w:gridCol").compactMap { Double($0.attributes["w:w"] ?? "") }
        let usable = widths.flatMap { $0.count == columns && $0.reduce(0, +) > 0 ? $0 : nil }
        let total = usable?.reduce(0, +) ?? 1
        return Table(cells: rows.isEmpty ? [[Cell()]] : rows, columnWidths: usable?.map { $0 / total }, rowHeights: heights)
    }

    /// Rows or cells, including ones wrapped in content controls or tracked changes.
    private static func unwrapped(_ element: Element, _ name: String) -> [Element] {
        element.children.flatMap { child -> [Element] in
            if child.name == name { return [child] }
            return ["w:sdt", "w:sdtContent", "w:ins", "w:customXml"].contains(child.name) ? unwrapped(child, name) : []
        }
    }

    /// A count from a file, kept small enough that a damaged one cannot use all the memory.
    private static func count(_ element: Element?) -> Int { min(max(Int(element?.value ?? "") ?? 0, 0), 63) }

    private static func margin(_ element: Element?) -> Double? {
        let side = element?["w:left"] ?? element?["w:start"]
        return side.flatMap { Double($0.attributes["w:w"] ?? "") }.map { min(max($0 / twipsPerPoint, 0), 72) }
    }

    private func read(_ properties: Element?, into format: inout CellFormat) {
        guard let properties else { return }
        if let shading = properties["w:shd"] { format.background = DocumentColor(hex: shading.attributes["w:fill"]) }
        if let borders = properties["w:tcBorders"] {
            read(borders: [borders], sides: ["w:top", "w:left", "w:bottom", "w:right"], into: &format, keepingWidth: true)
        }
        switch properties["w:vAlign"]?.value {
        case "center": format.verticalAlignment = .middle
        case "bottom": format.verticalAlignment = .bottom
        case "top": format.verticalAlignment = .top
        default: break
        }
    }

    /// tbird cells have one border, so this uses the first visible side.
    private func read(borders: [Element], sides: [String], into format: inout CellFormat, keepingWidth: Bool = false) {
        let found = borders.lazy.flatMap { element in sides.compactMap { element[$0] } }
        guard let border = found.first(where: { !["nil", "none"].contains($0.value) }) else {
            if !keepingWidth || found.first != nil { format.borderWidth = 0 }
            return
        }
        format.borderWidth = min(max((Double(border.attributes["w:sz"] ?? "") ?? 4) / 8, 0.25), 20)
        // A half-point line is Word's usual thin line, which is tbird's 1.
        if format.borderWidth == 0.5 { format.borderWidth = 1 }
        let color = DocumentColor(hex: border.attributes["w:color"])
        format.borderColor = color == DocumentColor(red: 0, green: 0, blue: 0) ? nil : color
    }
}
