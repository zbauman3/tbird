import EditorCore
import Foundation
import Testing
@testable import HTMLFormat

@Suite struct HTMLTests {
    private func read(_ html: String) -> ImportedDocument { HTMLFile.document(from: Data(html.utf8)) }
    private func paragraphs(_ document: RichDocument) -> [Paragraph] { document.paragraphs.map(\.paragraph) }
    private func text(_ change: (inout TextFormat) -> Void) -> TextFormat {
        var format = TextFormat()
        change(&format)
        return format
    }

    /// Everything tbird can store comes back the same.
    @Test func survivesARoundTrip() {
        var blocks: [Block] = NamedStyle.allCases.map { .paragraph(Paragraph("A \($0.rawValue)", format: ParagraphFormat(style: $0))) }
        let looks = [
            text { $0.bold = true }, text { $0.italic = true }, text { $0.underline = true }, text { $0.strikethrough = true },
            text { $0.script = .superscript }, text { $0.script = .subscript }, text { $0.smallCaps = true },
            text { $0.fontName = "Georgia"; $0.fontSize = 20.5 }, text { $0.fontWeight = .light }, text { $0.fontWeight = .heavy },
            text { $0.color = NamedColor.text[0].color }, text { $0.highlight = NamedColor.highlight[0].color },
            text { $0.letterSpacing = -0.5 }, text { $0.link = "https://example.com/?a=1&b=\"2\"" }, text { $0.link = "#place" },
            text { $0.bold = true; $0.italic = true; $0.color = NamedColor.text[5].color; $0.fontSize = 9 },
        ]
        blocks.append(.paragraph(Paragraph(looks.enumerated().flatMap { [Run("look \($0) <&> ", $1), Run("and ")] })))
        blocks.append(.paragraph(Paragraph([Run("light heading", text { $0.bold = false })], format: ParagraphFormat(style: .heading2))))
        blocks.append(.paragraph(Paragraph("  spaces  and\ttabs ")))
        blocks.append(.paragraph(Paragraph()))
        blocks.append(.paragraph(Paragraph()))
        var spaced = ParagraphFormat(indent: 2)
        spaced.alignment = .justified
        spaced.lineSpacing = 2
        spaced.spaceBefore = 10
        spaced.spaceAfter = 0
        spaced.anchor = "place"
        blocks.append(.paragraph(Paragraph("spaced", format: spaced)))
        var red = ListItem(.bulleted)
        red.markerColor = NamedColor.text[0].color
        let items: [(ListItem, Int)] = [
            (ListItem(.numbered), 0), (ListItem(.numbered), 2), (ListItem(.bulleted), 1), (ListItem(.numbered), 0),
            (ListItem(.checklist), 0), (ListItem(.checklist, isChecked: true), 1), (red, 0),
        ]
        func list(_ name: String) -> [Paragraph] { items.map { Paragraph(name, format: ParagraphFormat(indent: $0.1, list: $0.0)) } }
        blocks += (list("item") + list("")).map { .paragraph($0) }
        blocks.append(.paragraph(Paragraph("heading in a list", format: ParagraphFormat(style: .heading3, list: ListItem(.numbered)))))
        var cell = CellFormat()
        cell.background = NamedColor.highlight[1].color
        cell.borderColor = NamedColor.text[5].color
        cell.borderWidth = 2
        cell.padding = 12
        cell.verticalAlignment = .bottom
        var bare = CellFormat()
        bare.borderWidth = 0
        blocks.append(.table(Table(
            cells: [
                [Cell([Paragraph("a"), Paragraph("b", format: ParagraphFormat(style: .heading1))], format: cell), Cell(list("in"), format: bare)],
                [Cell(), Cell([Paragraph([Run("white", text { $0.color = NamedColor.text[11].color })])], format: cell)],
            ],
            columnWidths: [0.25, 0.75], rowHeights: [0, 40]
        )))
        blocks.append(.paragraph(Paragraph("end")))

        let document = RichDocument(blocks)
        let imported = read(HTMLWriter.page(for: document))
        #expect(imported.leftOut.isEmpty)
        #expect(imported.document.blocks.count == document.blocks.count)
        for (new, old) in zip(paragraphs(imported.document), paragraphs(document)) {
            #expect(new.text == old.text)
            #expect(new.format == old.format)
            #expect(new.runs.count == old.runs.count)
            for (new, old) in zip(new.runs, old.runs) { #expect(new == old) }
        }
        #expect(imported.document == document)
        #expect(read(HTMLWriter.page(for: RichDocument())).document == RichDocument())
    }

    /// What Google Docs puts on the clipboard.
    @Test func readsGoogleDocs() {
        let span = "font-family:Arial,sans-serif;color:#000000;background-color:transparent;font-style:normal;font-variant:normal;text-decoration:none;vertical-align:baseline;white-space:pre;white-space:pre-wrap;"
        let imported = read("""
        <meta charset='utf-8'><meta charset="utf-8"><b style="font-weight:normal;" id="docs-internal-guid-1"><h1 dir="ltr" style="line-height:1.38;margin-top:20pt;margin-bottom:6pt;"><span style="font-size:20pt;font-weight:400;\(span)">Plan</span></h1><p dir="ltr" style="line-height:1.38;margin-top:0pt;margin-bottom:0pt;"><span style="font-size:11pt;font-weight:400;\(span)">Some </span><span style="font-size:11pt;font-weight:700;\(span)">bold</span><a href="https://example.com/" style="text-decoration:none;"><span style="font-size:11pt;color:#1155cc;text-decoration:underline;">link</span></a></p><br /><ul style="margin-top:0;margin-bottom:0;padding-inline-start:48px;"><li dir="ltr" style="list-style-type:disc;font-size:11pt;" aria-level="1"><p dir="ltr" style="line-height:1.38;margin-top:0pt;margin-bottom:0pt;" role="presentation"><span style="font-size:11pt;\(span)">one</span></p></li><ul style="margin-top:0;margin-bottom:0;"><li dir="ltr" style="list-style-type:circle;" aria-level="2"><p dir="ltr" role="presentation"><span style="font-size:11pt;\(span)">two</span></p></li></ul></ul><ul><li role="checkbox" aria-checked="true" style="list-style-type:none;"><img src="data:image/png;base64,AA" alt="checked"/><p><span style="font-size:11pt;text-decoration:line-through;">done</span></p></li></ul><div dir="ltr" align="left"><table style="border:none;border-collapse:collapse;"><colgroup><col width="100"/><col width="300"/></colgroup><tbody><tr style="height:0pt"><td style="border-left:solid #000000 1pt;border-top:solid #000000 1pt;vertical-align:top;background-color:#d9ead3;padding:5pt 5pt 5pt 5pt;"><p><span style="font-size:11pt;">a</span></p></td><td style="border-top:solid #000000 1pt;"><br></td></tr></tbody></table></div></b><br class="Apple-interchange-newline">
        """)
        #expect(imported.leftOut.isEmpty)
        let found = paragraphs(imported.document)
        #expect(found.map(\.text) == ["Plan", "Some boldlink", "", "one", "two", "done", "a", "", ""])
        #expect(found[0].format.style == .heading1)
        #expect(found[0].format.lineSpacing == nil)
        #expect(found[0].runs[0].format == text { $0.fontName = "Arial"; $0.fontSize = 20; $0.bold = false })
        #expect(found[1].runs.map(\.format.bold) == [nil, true, nil])
        #expect(found[1].runs[2].format == text { $0.fontSize = 11; $0.link = "https://example.com/" })
        #expect(found[3...5].map(\.format.list?.kind) == [.bulleted, .bulleted, .checklist])
        #expect(found[3...5].map(\.format.indent) == [0, 1, 0])
        #expect(found[5].format.list?.isChecked == true)
        let table = imported.document.table(at: 6)
        #expect(table?.columnWidths == [0.25, 0.75])
        #expect(table?.rows[0][0].format.background?.css == "#d9ead3")
        #expect(table?.rows[0][0].format.padding == 5)
        #expect(table?.rows[0][0].format.borderColor == nil)
    }

    /// What Chrome puts on the clipboard for part of a website, with light and dark designs.
    @Test(arguments: [("rgb(32, 33, 34)", "rgb(255, 255, 255)"), ("rgb(230, 237, 243)", "rgb(13, 17, 23)")])
    func ordinaryWebsiteColorsAreNotKept(color: String, background: String) {
        let imported = read("""
        <meta charset='utf-8'><span style="color: \(color); font-family: -apple-system, &quot;Segoe UI&quot;, sans-serif; font-size: 16px; font-weight: 400; background-color: \(background); display: inline !important; float: none;">Hello<span>&nbsp;</span></span><b style="color: \(color); background-color: \(background);">there</b><span style="color: rgb(200, 0, 0); background-color: \(background);">red</span>
        """)
        let runs = paragraphs(imported.document)[0].runs
        #expect(runs.map(\.text) == ["Hello\u{a0}", "there", "red"])
        #expect(runs[0].format == text { $0.fontSize = 12 })
        #expect(runs[1].format == text { $0.bold = true })
        #expect(runs[2].format.color?.css == "#c80000")
    }

    @Test func followsStyleSheets() {
        let imported = read("""
        <html><head><title>No</title><style type="text/css">
        @import url("x.css"); /* .c1 { color: blue } */
        @media print { .c1 { color: green; } }
        .c1 { font-weight: 700; color: #ff0000 } p.c1 { color: #00ff00 } #x { color: #0000ff !important; }
        div.box p { text-align: center } .box > .c2, a:hover { font-style: italic }
        .gone { display: none }
        ul.lst-kix_abc-1 { list-style-type: none }
        </style></head><body>
        <p class="c1">one</p><p class="c1" id="x">two</p><div class="box"><p>three <span class="c2">four</span></p></div>
        <p class="gone">hidden</p>
        <ol class="lst-kix_abc-1 start"><li style="list-style-type: lower-latin">deep</li></ol>
        <h2 id="h.1">Here</h2><p><a href="#h.1">there</a> <a href="#nowhere">lost</a>
        <a href="https://www.google.com/url?q=https://example.com/a&amp;sa=D">out</a></p>
        </body></html>
        """)
        let found = paragraphs(imported.document)
        #expect(found.map(\.text) == ["one", "two", "three four", "deep", "Here", "there lost out"])
        #expect(found[0].runs[0].format.bold == true)
        #expect(found[0].runs[0].format.color?.css == "#00ff00")
        #expect(found[1].runs[0].format.color?.css == "#0000ff")
        #expect(found[2].format.alignment == .center)
        #expect(found[2].runs.last?.format.italic == true)
        #expect(found[3].format.list?.kind == .numbered && found[3].format.indent == 1)
        #expect(found[4].format.anchor == "h.1")
        #expect(found[5].runs.map(\.format.link) == ["#h.1", nil, "https://example.com/a"])
        #expect(imported.leftOut.map(\.name) == ["Links to other files or headings"])
    }

    /// Items pass their look on to the lists inside them, so those have to say when theirs differs.
    @Test func nestedListsKeepTheirOwnLook() {
        func item(_ text: String, _ kind: ListKind, _ indent: Int, _ change: (inout ParagraphFormat) -> Void = { _ in }) -> Block {
            var format = ParagraphFormat(indent: indent, list: ListItem(kind))
            change(&format)
            return .paragraph(Paragraph(text, format: format))
        }
        let document = RichDocument([
            item(" one  two", .bulleted, 0) { $0.alignment = .right; $0.lineSpacing = 2 },
            item("inner", .numbered, 1), item("other", .checklist, 1), item("last", .bulleted, 0),
            .paragraph(Paragraph("between")),
            item("deep", .bulleted, 2), item("less", .numbered, 1), item("  x", .numbered, 2), item("", .numbered, 2),
        ])
        #expect(HTMLFile.document(from: Data(HTMLWriter.page(for: document).utf8)).document == document)
    }

    @Test func readsShortFontsAndSkipsHiddenCells() {
        let imported = read("""
        <style>p.p1 { margin: 0; font: italic bold 24.0px/2 'Helvetica Neue', Arial }</style>
        <p class="p1">one</p><table><tr><td style="display: none">hidden</td><td>two</td></tr></table>
        """)
        #expect(imported.document.text == "one\ntwo\n")
        let format = paragraphs(imported.document)[0].runs[0].format
        #expect(format.bold == true && format.italic == true && format.fontSize == 18 && format.fontName == "Helvetica Neue")
    }

    @Test func readsMessyPages() {
        #expect(read("just text").document.text == "just text")
        #expect(read("").document == RichDocument())
        #expect(read("<p>one<p>two<b>bold</p>three").document.text == "one\ntwobold\nthree")
        #expect(read("a<br>b<br><br>c<br>").document.text == "a\nb\n\nc")
        #expect(read("<div>a\n   b <i> c</i></div>\n\n<div> d </div>").document.text == "a b c\nd")
        #expect(read("<pre>\nlet a\n  b\n</pre>").document.text == "let a\n  b")
        #expect(read("<p>&nbsp;</p><p>x</p>").document.text == "\nx")
        #expect(read("<ul><li>a<p>more</p><ul><li>b</ul><li></li></ul>").document.text == "a\nmore\nb\n")
        #expect(read("<p>caf&eacute; ü “x”</p>").document.text == "café ü “x”")
        let old = HTMLFile.document(from: "<meta charset='windows-1252'><p>caf\u{e9}</p>".data(using: .windowsCP1252)!)
        #expect(old.document.text == "café")
        let deep = String(repeating: "<div>", count: 200) + "x"
        #expect(read(deep).document.text == "x")
        _ = read(String(repeating: "<div>", count: 5000) + "x")
    }

    @Test func listsWhatItCannotKeep() {
        let imported = read("""
        <blockquote>quote</blockquote><img src="a.png"><hr><code>code</code><iframe src="x"></iframe><script>no()</script>
        <table><caption>Title</caption><tr><th rowspan="2">a</th><td colspan="2">b</td></tr><tr><td>c<table><tr><td>in</td></tr></table></td><td>d</td></tr></table>
        """)
        #expect(imported.document.text == "quote\ncode\nTitle\na\nb\n\n\nc\nin\nd\n")
        #expect(imported.document.paragraphs.first { $0.paragraph.text == "a" }?.paragraph.runs[0].format.bold == true)
        #expect(Set(imported.leftOut.map(\.name)) == [
            "Block quotes", "Images", "Horizontal lines", "Code formatting", "Videos and other embedded content", "Merged cells", "Tables inside tables",
        ])
    }
}
