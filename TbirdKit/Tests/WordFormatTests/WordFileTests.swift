import EditorCore
import Foundation
import Testing
@testable import WordFormat

private let namespaces = """
xmlns:w="w" xmlns:r="r" xmlns:w14="w14" xmlns:mc="mc" xmlns:m="m" xmlns:a="a" xmlns:pic="pic" xmlns:v="v" xmlns:o="o" xmlns:wps="wps"
"""

/// Reads a Word file made from the given parts.
private func imported(_ body: String, styles: String = "", numbering: String = "", links: String = "", more: [(String, String)] = []) throws -> ImportedDocument {
    let files = [
        ("word/document.xml", "<w:document \(namespaces)><w:body>\(body)</w:body></w:document>"),
        ("word/styles.xml", "<w:styles \(namespaces)>\(styles)</w:styles>"),
        ("word/numbering.xml", "<w:numbering \(namespaces)>\(numbering)</w:numbering>"),
        ("word/_rels/document.xml.rels", "<Relationships>\(links)</Relationships>"),
    ] + more
    return try WordFile.document(from: ZipArchive.data(for: files.map { ($0.0, Data($0.1.utf8)) }))
}

private func paragraphs(_ document: RichDocument) -> [Paragraph] { document.paragraphs.map(\.paragraph) }

@Suite struct WordRoundTripTests {
    /// One of everything tbird can hold.
    private func everything() -> RichDocument {
        var formats: [TextFormat] = []
        func add(_ change: (inout TextFormat) -> Void) {
            var format = TextFormat()
            change(&format)
            formats.append(format)
        }
        add { $0.bold = true }
        add { $0.italic = true }
        add { $0.underline = true }
        add { $0.strikethrough = true }
        add { $0.smallCaps = true }
        add { $0.script = .superscript }
        add { $0.script = .subscript }
        add { $0.fontName = "Georgia" }
        add { $0.fontSize = 22.5 }
        add { $0.color = NamedColor.text[0].color }
        add { $0.highlight = NamedColor.highlight[0].color }
        add { $0.letterSpacing = 1.5 }
        add { $0.link = "https://example.com/?a=1&b=2" }
        add { $0.link = "#part" }
        var blocks: [Block] = NamedStyle.allCases.map { .paragraph(Paragraph($0.title, format: ParagraphFormat(style: $0))) }
        blocks.append(.paragraph(Paragraph(formats.enumerated().map { Run("run \($0) <&> \"é\" 😀\t", $1) })))
        for alignment in Alignment.allCases where alignment != .left {
            var format = ParagraphFormat(indent: 2)
            format.alignment = alignment
            format.lineSpacing = 2
            format.spaceBefore = 3
            format.spaceAfter = 0
            blocks.append(.paragraph(Paragraph("aligned", format: format)))
        }
        var anchored = ParagraphFormat(style: .heading2)
        anchored.anchor = "part"
        blocks.append(.paragraph(Paragraph("Part", format: anchored)))
        let items: [(ListKind, Int)] = [(.numbered, 0), (.numbered, 1), (.numbered, 1), (.numbered, 0), (.bulleted, 0), (.bulleted, 2), (.checklist, 0), (.checklist, 1)]
        for (index, (kind, indent)) in items.enumerated() {
            let item = ListItem(kind, isChecked: index == 7, markerColor: index % 2 == 0 ? nil : NamedColor.text[3].color)
            blocks.append(.paragraph(Paragraph("item \(index)", format: ParagraphFormat(indent: indent, list: item))))
        }
        var cell = CellFormat()
        cell.background = NamedColor.highlight[2].color
        cell.borderColor = NamedColor.text[1].color
        cell.borderWidth = 2
        cell.padding = 12
        cell.verticalAlignment = .middle
        var plain = CellFormat()
        plain.borderWidth = 0
        blocks.append(.table(Table(
            cells: [[Cell([Paragraph("a"), Paragraph("b")], format: cell), Cell(format: plain)], [Cell([Paragraph("c")]), Cell([Paragraph("d")])]],
            columnWidths: [0.25, 0.75], rowHeights: [0, 40]
        )))
        blocks.append(.paragraph(Paragraph()))
        return RichDocument(blocks)
    }

    /// The font Word shows in place of the system font comes back by name. Take it out to compare.
    private func withoutStandardFont(_ document: RichDocument) -> RichDocument {
        func clean(_ paragraph: Paragraph) -> Paragraph {
            Paragraph(paragraph.runs.map { run in
                var run = run
                if run.format.fontName == WordWriter.standardFont { run.format.fontName = nil }
                return run
            }, format: paragraph.format)
        }
        return RichDocument(document.blocks.map { block in
            switch block {
            case .paragraph(let paragraph): .paragraph(clean(paragraph))
            case .table(let table): .table(Table(
                cells: table.rows.map { $0.map { Cell($0.paragraphs.map(clean), format: $0.format) } },
                columnWidths: table.columnWidths, rowHeights: table.rowHeights
            ))
            }
        })
    }

    @Test func everythingSurvivesARoundTrip() throws {
        let original = everything()
        let result = try WordFile.document(from: WordFile.data(for: original))
        #expect(result.leftOut.isEmpty)
        let copy = withoutStandardFont(result.document)
        #expect(copy.blocks.count == original.blocks.count)
        for (new, old) in zip(paragraphs(copy), paragraphs(original)) { #expect(new == old) }
        #expect(copy.blocks == original.blocks)
    }

    /// Checks against the Mac's own Word support, which shares no code with this module.
    @Test func macOSCanReadWhatWeWrite() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "test.docx")
        try WordFile.data(for: everything()).write(to: file)
        for tool in ["/usr/bin/xmllint", "/usr/bin/textutil"] {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.currentDirectoryURL = folder
            if tool.hasSuffix("xmllint") {
                let unzip = Process()
                unzip.executableURL = URL(filePath: "/usr/bin/unzip")
                unzip.arguments = ["-q", file.path, "-d", folder.path]
                try unzip.run()
                unzip.waitUntilExit()
                #expect(unzip.terminationStatus == 0)
                process.arguments = ["--noout", "word/document.xml", "word/styles.xml", "word/numbering.xml", "word/_rels/document.xml.rels", "_rels/.rels"]
            } else {
                process.arguments = ["-convert", "txt", "-output", "out.txt", file.path]
            }
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0, "\(tool)")
        }
        let text = try String(contentsOf: folder.appending(path: "out.txt"), encoding: .utf8)
        for expected in ["Heading 3", "run 4 <&> \"é\" 😀", "aligned", "item 7", "d"] { #expect(text.contains(expected), "\(expected)") }
    }

    @Test func readsWhatMacOSWrites() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let html = """
        <p style="font-family:Georgia;font-size:16px">One <b>bold</b> <u>line</u></p>
        <p style="text-align:center">Middle</p><p>End</p>
        """
        try Data(html.utf8).write(to: folder.appending(path: "in.html"))
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/textutil")
        process.currentDirectoryURL = folder
        process.arguments = ["-convert", "docx", "-output", "out.docx", "in.html"]
        try process.run()
        process.waitUntilExit()
        let document = try WordFile.document(from: Data(contentsOf: folder.appending(path: "out.docx"))).document
        #expect(document.text.contains("One bold line"))
        let runs = paragraphs(document).flatMap(\.runs)
        #expect(runs.first { $0.text == "bold" }?.format.bold == true)
        #expect(runs.first { $0.text == "bold" }?.format.fontName == "Georgia")
        #expect(runs.first { $0.text == "line" }?.format.underline == true)
        #expect(paragraphs(document).first { $0.text == "Middle" }?.format.alignment == .center)
    }
}

@Suite struct WordImportTests {
    @Test func keepsWordsLookAndNamesItsStyles() throws {
        let styles = """
        <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:asciiTheme="minorHAnsi"/><w:sz w:val="22"/></w:rPr></w:rPrDefault>
        <w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>
        <w:style w:type="paragraph" w:default="1" w:styleId="Standard"><w:name w:val="Normal"/></w:style>
        <w:style w:type="paragraph" w:styleId="berschrift1"><w:name w:val="heading 1"/><w:basedOn w:val="Standard"/>
        <w:pPr><w:spacing w:before="360"/></w:pPr><w:rPr><w:color w:val="2F5496"/><w:sz w:val="32"/></w:rPr></w:style>
        <w:style w:type="paragraph" w:styleId="Mine"><w:name w:val="Mine"/><w:basedOn w:val="berschrift1"/><w:rPr><w:b/></w:rPr></w:style>
        """
        let result = try imported("""
        <w:p><w:pPr><w:pStyle w:val="Mine"/></w:pPr><w:r><w:t>Head</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:b/><w:color w:val="000000"/></w:rPr><w:t xml:space="preserve">Body </w:t></w:r></w:p>
        """, styles: styles, more: [("word/theme/theme1.xml", """
        <a:theme \(namespaces)><a:themeElements><a:fontScheme><a:minorFont><a:latin typeface="Aptos"/></a:minorFont></a:fontScheme></a:themeElements></a:theme>
        """)])
        #expect(result.leftOut.isEmpty)
        let (head, body) = (paragraphs(result.document)[0], paragraphs(result.document)[1])
        #expect(head.format.style == .heading1)
        #expect(head.format.spaceBefore == nil)
        #expect(head.format.spaceAfter == 8)
        #expect(head.runs[0].format.fontSize == 16)
        #expect(head.runs[0].format.fontName == "Aptos")
        #expect(head.runs[0].format.bold == nil)
        #expect(head.runs[0].format.color?.hex == "2F5496")
        #expect(body.text == "Body ")
        #expect(body.runs[0].format.bold == true)
        #expect(body.runs[0].format.color == nil)
        #expect(abs((body.format.lineSpacing ?? 0) - 1.079) < 0.001)
    }

    @Test func listsEverythingItLeavesOut() throws {
        let result = try imported("""
        <w:p><w:r><w:drawing><pic:pic/></w:drawing></w:r><w:r><w:drawing><pic:pic/></w:drawing></w:r></w:p>
        <w:p><w:r><mc:AlternateContent><mc:Choice><w:drawing><w:txbxContent><w:p/></w:txbxContent></w:drawing></mc:Choice>
        <mc:Fallback><w:pict/></mc:Fallback></mc:AlternateContent><w:t>kept</w:t><w:br w:type="page"/><w:footnoteReference w:id="1"/>
        <w:commentReference w:id="1"/></w:r><m:oMath/><w:ins><w:r><w:t> new</w:t></w:r></w:ins><w:del><w:r><w:delText>old</w:delText></w:r></w:del>
        <w:r><w:rPr><w:vanish/></w:rPr><w:t>secret</w:t></w:r></w:p>
        <w:sdt><w:sdtPr><w:docPartObj><w:docPartGallery w:val="Table of Contents"/></w:docPartObj></w:sdtPr>
        <w:sdtContent><w:p><w:r><w:t>Contents</w:t></w:r></w:p></w:sdtContent></w:sdt>
        <w:sectPr><w:headerReference r:id="h"/><w:footerReference r:id="f"/><w:cols w:num="2"/></w:sectPr>
        """, links: "<Relationship Id=\"h\" Target=\"header1.xml\"/><Relationship Id=\"f\" Target=\"footer1.xml\"/>", more: [
            ("word/header1.xml", "<w:hdr \(namespaces)><w:p><w:r><w:t>Top</w:t></w:r></w:p></w:hdr>"),
            ("word/footer1.xml", "<w:ftr \(namespaces)><w:p/></w:ftr>"),
        ])
        #expect(result.document.text == "\nkept new")
        let counts = Dictionary(uniqueKeysWithValues: result.leftOut.map { ($0.name, $0.count) })
        #expect(counts == [
            "Images": 2, "Text boxes": 1, "Page breaks": 1, "Footnotes": 1, "Comments": 1, "Equations": 1, "Tracked changes": 2,
            "Hidden text": 1, "Table of contents": 1, "Headers": 1, "Columns": 1,
        ])
    }

    @Test func readsListsLinksAndFields() throws {
        let numbering = """
        <w:abstractNum w:abstractNumId="5"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum>
        <w:abstractNum w:abstractNumId="6"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="☐"/></w:lvl></w:abstractNum>
        <w:num w:numId="1"><w:abstractNumId w:val="5"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="6"/></w:num>
        """
        func item(_ list: Int, _ text: String) -> String {
            "<w:p><w:pPr><w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"\(list)\"/></w:numPr></w:pPr><w:r><w:t>\(text)</w:t></w:r></w:p>"
        }
        let result = try imported(item(1, "one") + "<w:p><w:r><w:t>text</w:t></w:r></w:p>" + item(1, "two") + item(2, "box") + item(0, "none") + """
        <w:p><w:bookmarkStart w:id="0" w:name="spot"/><w:r><w:t>a</w:t><w:br/><w:t>b</w:t></w:r></w:p>
        <w:p><w:hyperlink w:anchor="spot"><w:r><w:t>in</w:t></w:r></w:hyperlink><w:hyperlink w:anchor="gone"><w:r><w:t>lost</w:t></w:r></w:hyperlink>
        <w:hyperlink r:id="bad"><w:r><w:t>bad</w:t></w:r></w:hyperlink>
        <w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText> HYPERLINK "https://example.com" </w:instrText></w:r>
        <w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>out</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>
        """, numbering: numbering, links: "<Relationship Id=\"bad\" Target=\"file:///etc/passwd\"/>")
        let found = paragraphs(result.document)
        #expect(found.map { $0.format.list?.kind } == [.numbered, nil, .numbered, .checklist, nil, nil, nil, nil])
        #expect(found.map(\.text) == ["one", "text", "two", "box", "none", "a", "b", "inlostbadout"])
        #expect(found[7].runs.map(\.format.link) == ["#spot", nil, "https://example.com"])
        #expect(result.document.position(ofLink: "#spot") == found[..<5].reduce(0) { $0 + $1.length + 1 })
        #expect(result.leftOut.map(\.name) == ["Numbering that continues after other text"])
    }

    @Test func aLineBreakInAnItemDoesNotStartAnother() throws {
        let numbering = """
        <w:abstractNum w:abstractNumId="5"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum>
        <w:num w:numId="1"><w:abstractNumId w:val="5"/></w:num>
        """
        let item = "<w:p><w:pPr><w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"1\"/></w:numPr></w:pPr><w:r><w:t>one</w:t><w:br/><w:t>more</w:t></w:r></w:p>"
        let found = paragraphs(try imported(item + item, numbering: numbering).document)
        #expect(found.map(\.text) == ["one", "more", "one", "more"])
        #expect(found.map(\.format.list?.kind) == [.numbered, nil, .numbered, nil])
        #expect(found.map(\.format.indent) == [0, 1, 0, 1])
    }

    @Test func splitsMergedCellsAndUsesTableStyles() throws {
        let styles = """
        <w:style w:type="table" w:styleId="Fancy"><w:name w:val="Fancy"/>
        <w:tblPr><w:tblBorders><w:top w:val="single" w:sz="8" w:color="FF0000"/></w:tblBorders></w:tblPr>
        <w:tblStylePr w:type="firstRow"><w:rPr><w:b/></w:rPr><w:tcPr><w:shd w:fill="112233"/></w:tcPr></w:tblStylePr></w:style>
        """
        func cell(_ text: String, _ properties: String = "") -> String { "<w:tc><w:tcPr>\(properties)</w:tcPr><w:p><w:r><w:t>\(text)</w:t></w:r></w:p></w:tc>" }
        let result = try imported("""
        <w:tbl><w:tblPr><w:tblStyle w:val="Fancy"/><w:tblLook w:val="0420"/></w:tblPr><w:tblGrid><w:gridCol w:w="100"/><w:gridCol w:w="300"/></w:tblGrid>
        <w:tr>\(cell("wide", "<w:gridSpan w:val=\"2\"/>"))</w:tr>
        <w:tr>\(cell("tall", "<w:vMerge w:val=\"restart\"/>"))\(cell("x"))</w:tr><w:tr>\(cell("", "<w:vMerge/>"))\(cell("y"))</w:tr></w:tbl>
        """, styles: styles)
        let table = try #require(result.document.table(at: 0))
        #expect(table.rows.map { $0.map { $0.paragraphs[0].text } } == [["wide", ""], ["tall", "x"], ["", "y"]])
        #expect(table.columnWidths == [0.25, 0.75])
        #expect(table.rows[0][0].format.background?.hex == "112233")
        #expect(table.rows[0][0].paragraphs[0].runs[0].format.bold == true)
        #expect(table.rows[1][0].format.background == nil)
        #expect(table.rows[1][0].format.borderColor?.hex == "FF0000")
        #expect(result.leftOut == [LeftOutItem("Merged cells", count: 2, note: "They were split into separate cells. Their text is in the first one.")])
    }

    @Test func refusesBadFiles() throws {
        #expect(throws: WordFile.ReadError.damaged) { try WordFile.document(from: Data()) }
        #expect(throws: WordFile.ReadError.damaged) { try WordFile.document(from: Data("hello".utf8)) }
        #expect(throws: WordFile.ReadError.damaged) { try WordFile.document(from: ZipArchive.data(for: [("a.txt", Data("a".utf8))])) }
        #expect(throws: WordFile.ReadError.protectedOrOld) { try WordFile.document(from: Data([0xd0, 0xcf, 0x11, 0xe0, 1, 2])) }
        #expect(throws: WordFile.ReadError.damaged) { try imported("<w:p>") }
        // Damage anywhere must give an error or a document, never a crash.
        let good = try WordFile.data(for: RichDocument(text: "Hello there"))
        for index in stride(from: 0, to: good.count, by: 7) {
            var bad = good
            bad[index] ^= 0xff
            _ = try? WordFile.document(from: bad)
            _ = try? WordFile.document(from: good.prefix(index))
        }
    }

    /// Such numbers would crash later, or make the document impossible to save.
    @Test(arguments: ["nan", "inf", "-inf", "1e300"])
    func ignoresImpossibleNumbers(_ number: String) throws {
        let result = try imported("""
        <w:p><w:pPr><w:spacing w:before="\(number)" w:line="\(number)"/><w:ind w:left="\(number)"/></w:pPr>
        <w:r><w:rPr><w:sz w:val="\(number)"/><w:spacing w:val="\(number)"/></w:rPr><w:t>text</w:t></w:r></w:p>
        """)
        let plain = try imported("<w:p><w:r><w:t>text</w:t></w:r></w:p>")
        #expect(result.document == plain.document)
    }

    @Test func headingsInListsKeepTheirBullets() throws {
        let format = ParagraphFormat(style: .heading2, indent: 1, list: ListItem(.bulleted))
        let copy = try WordFile.document(from: WordFile.data(for: RichDocument([.paragraph(Paragraph("Head", format: format))])))
        #expect(copy.document.paragraphs[0].paragraph.format == format)
        #expect(copy.leftOut.isEmpty)
    }

    @Test func linksToHeadingsHaveNamesThatWordAccepts() throws {
        var format = ParagraphFormat(style: .heading1), link = TextFormat()
        format.anchor = "1234-abc"
        link.link = "#1234-abc"
        let document = RichDocument([.paragraph(Paragraph("Head", format: format)), .paragraph(Paragraph([Run("go", link)]))])
        let copy = try WordFile.document(from: WordFile.data(for: document)).document
        #expect(copy.paragraphs[0].paragraph.format.anchor == "_1234_abc")
        #expect(copy.paragraphs[1].paragraph.runs[0].format.link == "#_1234_abc")
    }

    @Test func linksToHeadingsStayApart() throws {
        let anchors = ["第一章", "第二章", "A-b", "a-B", "long " + String(repeating: "x", count: 60) + "1", "long " + String(repeating: "x", count: 60) + "2"]
        let document = RichDocument(anchors.map { anchor in
            var format = ParagraphFormat(style: .heading1)
            format.anchor = anchor
            return .paragraph(Paragraph(anchor, format: format))
        } + anchors.map { anchor in
            var link = TextFormat()
            link.link = "#" + anchor
            return .paragraph(Paragraph([Run("to " + anchor, link)]))
        })
        let copy = try WordFile.document(from: WordFile.data(for: document)).document
        for (index, anchor) in anchors.enumerated() {
            let link = try #require(copy.paragraphs[anchors.count + index].paragraph.runs[0].format.link)
            let position = try #require(copy.position(ofLink: link))
            #expect(copy.paragraph(at: position).paragraph.text == anchor)
            #expect(link.count <= 41)
        }
    }
}
