import EditorCore
import Foundation

/// Turns a document into the parts of a Word file.
struct WordWriter {
    /// Word has no version of the Mac's system font. Arial is close, and every computer has it.
    static let standardFont = "Arial"
    /// Letter paper with one-inch margins leaves this much room, in twentieths of a point.
    private static let pageWidth = 9360.0

    private var links: [String] = []
    private var bookmarks = 0
    /// The name in Word for each anchor.
    private var names: [String: String] = [:]
    private var usedNames: Set<String> = []
    private var controls = 0
    /// For each numbered list, the level and number it starts from.
    private var numberedLists: [(level: Int, start: Int)] = []
    private var counts: [Int: Int] = [:]

    mutating func files(for document: RichDocument) -> [(name: String, content: Data)] {
        let paragraphs = document.paragraphs
        var body = "", next = 0
        let markers = RichDocument.listMarkers(for: paragraphs)
        for (index, block) in document.blocks.enumerated() {
            switch block {
            case .paragraph(let paragraph):
                body += xml(paragraph, marker: markers[next])
                next += 1
            case .table(let table):
                // Word joins tables that touch.
                if index > 0, case .table = document.blocks[index - 1] { body += "<w:p/>" }
                body += "<w:tbl><w:tblPr><w:tblW w:w=\"5000\" w:type=\"pct\"/><w:tblLayout w:type=\"fixed\"/></w:tblPr><w:tblGrid>"
                let widths = table.columnWidths.map { Int(($0 * Self.pageWidth).rounded()) }
                body += widths.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined() + "</w:tblGrid>"
                for (row, cells) in table.rows.enumerated() {
                    body += "<w:tr>"
                    if table.rowHeights[row] > 0 {
                        body += "<w:trPr><w:trHeight w:val=\"\(twips(table.rowHeights[row]))\" w:hRule=\"atLeast\"/></w:trPr>"
                    }
                    for (column, cell) in cells.enumerated() {
                        body += "<w:tc>" + xml(cell.format, width: widths[column])
                        for paragraph in cell.paragraphs {
                            body += xml(paragraph, marker: markers[next])
                            next += 1
                        }
                        body += "</w:tc>"
                    }
                    body += "</w:tr>"
                }
                body += "</w:tbl>"
            }
        }
        body += """
        <w:sectPr><w:pgSz w:w="12240" w:h="15840"/>\
        <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr>
        """
        let main = "<w:document \(Self.namespaces)><w:body>\(body)</w:body></w:document>"
        return [
            ("[Content_Types].xml", Self.contentTypes), ("_rels/.rels", Self.packageLinks), ("word/document.xml", main),
            ("word/styles.xml", Self.styles), ("word/numbering.xml", numbering), ("word/_rels/document.xml.rels", documentLinks),
        ].map { ($0.0, Data((Self.header + $0.1).utf8)) }
    }

    // MARK: Paragraphs

    private mutating func xml(_ paragraph: Paragraph, marker: ListMarker?) -> String {
        let format = paragraph.format
        var properties = "", content = ""
        if format.style != .normal { properties += "<w:pStyle w:val=\"\(Self.id(format.style))\"/>" }
        // The order of these is fixed by the format.
        switch marker {
        case .bullet(let level):
            properties += "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"1\"/></w:numPr>"
        case .number(let number, let level):
            properties += "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(listID(number, level))\"/></w:numPr>"
        default: break
        }
        var spacing = ""
        if let before = format.spaceBefore { spacing += " w:before=\"\(twips(before))\"" }
        if let after = format.spaceAfter { spacing += " w:after=\"\(twips(after))\"" }
        if let line = format.lineSpacing { spacing += " w:line=\"\(Int((line * 240).rounded()))\" w:lineRule=\"auto\"" }
        if !spacing.isEmpty { properties += "<w:spacing\(spacing)/>" }
        if case .checkbox = marker {
            properties += "<w:ind w:left=\"\((format.indent + 1) * 720)\" w:hanging=\"360\"/>"
        } else if format.list == nil, format.indent > 0 {
            properties += "<w:ind w:left=\"\(format.indent * 720)\"/>"
        }
        if let alignment = format.alignment {
            properties += "<w:jc w:val=\"\(alignment == .justified ? "both" : alignment.rawValue)\"/>"
        }
        if let color = format.list?.markerColor { properties += "<w:rPr><w:color w:val=\"\(color.hex)\"/></w:rPr>" }

        if let anchor = format.anchor {
            bookmarks += 1
            content += "<w:bookmarkStart w:id=\"\(bookmarks)\" w:name=\"\(name(for: anchor))\"/><w:bookmarkEnd w:id=\"\(bookmarks)\"/>"
        }
        if case .checkbox(let isChecked) = marker {
            controls += 1
            content += """
            <w:sdt><w:sdtPr><w:id w:val="\(controls)"/><w14:checkbox><w14:checked w14:val="\(isChecked ? 1 : 0)"/>\
            <w14:checkedState w14:val="2612" w14:font="MS Gothic"/><w14:uncheckedState w14:val="2610" w14:font="MS Gothic"/>\
            </w14:checkbox></w:sdtPr><w:sdtContent><w:r><w:rPr><w:rFonts w:ascii="MS Gothic" w:eastAsia="MS Gothic" w:hAnsi="MS Gothic"/>\
            </w:rPr><w:t>\(isChecked ? "\u{2612}" : "\u{2610}")</w:t></w:r></w:sdtContent></w:sdt><w:r><w:tab/></w:r>
            """
        }
        for run in paragraph.runs { content += linked(run) }
        return "<w:p>" + (properties.isEmpty ? "" : "<w:pPr>\(properties)</w:pPr>") + content + "</w:p>"
    }

    /// Word counts list items itself. This starts a new list whenever its count would be wrong.
    private mutating func listID(_ number: Int, _ level: Int) -> Int {
        counts = counts.filter { $0.key <= level }
        if numberedLists.isEmpty || counts[level, default: 0] + 1 != number || (level == 0 && number == 1) {
            numberedLists.append((level, number))
            counts = [:]
        }
        counts[level] = number
        return numberedLists.count + 1
    }

    private mutating func linked(_ run: Run) -> String {
        guard let link = run.format.link else { return xml(run) }
        if link.hasPrefix("#") { return "<w:hyperlink w:anchor=\"\(name(for: String(link.dropFirst())))\">\(xml(run))</w:hyperlink>" }
        let index = links.firstIndex(of: link) ?? links.count
        if index == links.count { links.append(link) }
        return "<w:hyperlink r:id=\"link\(index + 1)\">\(xml(run))</w:hyperlink>"
    }

    private func xml(_ run: Run) -> String {
        let properties = (run.format.link == nil ? "" : "<w:rStyle w:val=\"Hyperlink\"/>") + Self.xml(run.format)
        let text = run.text.components(separatedBy: "\t").map {
            $0.isEmpty ? "" : "<w:t xml:space=\"preserve\">\(Self.escaped($0))</w:t>"
        }.joined(separator: "<w:tab/>")
        return "<w:r>" + (properties.isEmpty ? "" : "<w:rPr>\(properties)</w:rPr>") + text + "</w:r>"
    }

    private static func xml(_ format: TextFormat) -> String {
        func toggle(_ name: String, _ value: Bool?) -> String { value.map { $0 ? "<w:\(name)/>" : "<w:\(name) w:val=\"0\"/>" } ?? "" }
        // Word only has normal and bold, so heavier weights become bold.
        let isHeavy = format.fontWeight.map { [.semibold, .bold, .heavy, .black].contains($0) } ?? false
        var result = ""
        if let font = format.fontName.map(escaped) { result += "<w:rFonts w:ascii=\"\(font)\" w:hAnsi=\"\(font)\" w:cs=\"\(font)\"/>" }
        result += toggle("b", isHeavy ? true : format.bold) + toggle("i", format.italic)
        result += toggle("strike", format.strikethrough) + toggle("smallCaps", format.smallCaps)
        if let color = format.color { result += "<w:color w:val=\"\(color.hex)\"/>" }
        if let spacing = format.letterSpacing { result += "<w:spacing w:val=\"\(twips(spacing))\"/>" }
        if let size = format.fontSize { result += "<w:sz w:val=\"\(Int((size * 2).rounded()))\"/>" }
        if let underline = format.underline { result += "<w:u w:val=\"\(underline ? "single" : "none")\"/>" }
        if let highlight = format.highlight { result += "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(highlight.hex)\"/>" }
        switch format.script {
        case .superscript: result += "<w:vertAlign w:val=\"superscript\"/>"
        case .subscript: result += "<w:vertAlign w:val=\"subscript\"/>"
        case .normal: result += "<w:vertAlign w:val=\"baseline\"/>"
        case nil: break
        }
        return result
    }

    private func xml(_ format: CellFormat, width: Int) -> String {
        let border = format.borderWidth == 0 ? "w:val=\"nil\"" : """
        w:val="single" w:sz="\(max(Int((format.borderWidth == 1 ? 0.5 : format.borderWidth) * 8), 2))" w:space="0" \
        w:color="\(format.borderColor?.hex ?? "auto")"
        """
        var result = "<w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/><w:tcBorders>"
        result += ["top", "left", "bottom", "right"].map { "<w:\($0) \(border)/>" }.joined() + "</w:tcBorders>"
        if let color = format.background { result += "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(color.hex)\"/>" }
        result += "<w:tcMar>"
        result += ["top", "left", "bottom", "right"].map { "<w:\($0) w:w=\"\(twips(format.padding))\" w:type=\"dxa\"/>" }.joined()
        result += "</w:tcMar><w:vAlign w:val=\"\(format.verticalAlignment == .middle ? "center" : format.verticalAlignment.rawValue)\"/>"
        return result + "</w:tcPr>"
    }

    // MARK: Other parts

    private static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let main = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let namespaces = """
    xmlns:w="\(main)" xmlns:r="\(office)" xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml" \
    xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="w14"
    """

    private static let contentTypes: String = {
        let word = "application/vnd.openxmlformats-officedocument.wordprocessingml"
        return """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Override PartName="/word/document.xml" ContentType="\(word).document.main+xml"/>\
        <Override PartName="/word/styles.xml" ContentType="\(word).styles+xml"/>\
        <Override PartName="/word/numbering.xml" ContentType="\(word).numbering+xml"/></Types>
        """
    }()

    private static func relationships(_ items: [String]) -> String {
        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + items.joined() + "</Relationships>"
    }

    private static let packageLinks = relationships([
        "<Relationship Id=\"main\" Type=\"\(office)/officeDocument\" Target=\"word/document.xml\"/>",
    ])

    private var documentLinks: String {
        Self.relationships([
            "<Relationship Id=\"styles\" Type=\"\(Self.office)/styles\" Target=\"styles.xml\"/>",
            "<Relationship Id=\"numbering\" Type=\"\(Self.office)/numbering\" Target=\"numbering.xml\"/>",
        ] + links.enumerated().map { index, link in
            "<Relationship Id=\"link\(index + 1)\" Type=\"\(Self.office)/hyperlink\" Target=\"\(Self.escaped(link))\" TargetMode=\"External\"/>"
        })
    }

    private static func id(_ style: NamedStyle) -> String {
        style == .normal ? "Normal" : style.title.replacingOccurrences(of: " ", with: "")
    }

    private static let styles: String = {
        var result = "<w:styles xmlns:w=\"\(main)\"><w:docDefaults><w:rPrDefault><w:rPr>"
        result += "<w:rFonts w:ascii=\"\(standardFont)\" w:hAnsi=\"\(standardFont)\" w:cs=\"\(standardFont)\"/>"
        result += "</w:rPr></w:rPrDefault><w:pPrDefault/></w:docDefaults>"
        for style in NamedStyle.allCases {
            let isNormal = style == .normal
            let name = isNormal ? "Normal" : style.headingLevel.map { "heading \($0)" } ?? style.title
            result += "<w:style w:type=\"paragraph\"\(isNormal ? " w:default=\"1\"" : "") w:styleId=\"\(id(style))\"><w:name w:val=\"\(name)\"/>"
            if !isNormal { result += "<w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/>" }
            result += "<w:qFormat/><w:pPr>"
            if style.headingLevel != nil { result += "<w:keepNext/>" }
            result += "<w:spacing w:before=\"\(twips(style.spacing.before))\" w:after=\"\(twips(style.spacing.after))\""
            result += " w:line=\"\(Int(ParagraphFormat.defaultLineSpacing * 240))\" w:lineRule=\"auto\"/>"
            if let level = style.headingLevel { result += "<w:outlineLvl w:val=\"\(level - 1)\"/>" }
            result += "</w:pPr><w:rPr>\(xml(style.textFormat))</w:rPr></w:style>"
        }
        return result + """
        <w:style w:type="character" w:styleId="Hyperlink"><w:name w:val="Hyperlink"/><w:rPr><w:color w:val="0563C1"/>\
        <w:u w:val="single"/></w:rPr></w:style></w:styles>
        """
    }()

    private var numbering: String {
        func list(_ id: Int, _ format: (Int) -> (String, String)) -> String {
            "<w:abstractNum w:abstractNumId=\"\(id)\"><w:multiLevelType w:val=\"hybridMultilevel\"/>" + (0...8).map { level in
                let (kind, text) = format(level)
                return """
                <w:lvl w:ilvl="\(level)"><w:start w:val="1"/><w:numFmt w:val="\(kind)"/><w:lvlText w:val="\(text)"/>\
                <w:lvlJc w:val="left"/><w:pPr><w:ind w:left="\((level + 1) * 720)" w:hanging="360"/></w:pPr></w:lvl>
                """
            }.joined() + "</w:abstractNum>"
        }
        var result = "<w:numbering xmlns:w=\"\(Self.main)\">"
        result += list(0) { ("bullet", ListMarker.bullet(level: $0).text) }
        result += list(1) { (["decimal", "lowerLetter", "lowerRoman"][$0 % 3], "%\($0 + 1).") }
        result += "<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num>"
        for (index, start) in numberedLists.enumerated() {
            result += "<w:num w:numId=\"\(index + 2)\"><w:abstractNumId w:val=\"1\"/>"
            result += (0...8).map { level in
                let first = level == start.level ? start.start : 1
                return "<w:lvlOverride w:ilvl=\"\(level)\"><w:startOverride w:val=\"\(first)\"/></w:lvlOverride>"
            }.joined() + "</w:num>"
        }
        return result + "</w:numbering>"
    }

    // MARK: Values

    private static func escaped(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            // XML does not allow control characters.
            case _ where scalar.value < 32 || scalar.value == 0xfffe || scalar.value == 0xffff: break
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Word only accepts short names of letters, digits, and underscores that do not start with a digit. Different anchors,
    /// such as two in Chinese, have to stay different, and Word does not tell capital letters apart.
    private mutating func name(for anchor: String) -> String {
        if let known = names[anchor] { return known }
        var base = String(anchor.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }.prefix(32))
        if base.first?.isLetter != true { base = "_" + base }
        var name = base, number = 2
        while !usedNames.insert(name.lowercased()).inserted {
            name = "\(base)_\(number)"
            number += 1
        }
        names[anchor] = name
        return name
    }

    private static func twips(_ points: Double) -> Int { Int((points * twipsPerPoint).rounded()) }
    private func twips(_ points: Double) -> Int { Self.twips(points) }
}
