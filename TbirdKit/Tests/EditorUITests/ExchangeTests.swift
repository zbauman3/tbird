import AppKit
import EditorCore
import PDFKit
import Testing
@testable import EditorUI

private func sample() -> RichDocument {
    var bold = TextFormat()
    bold.bold = true
    bold.fontName = "Georgia"
    bold.fontSize = 20
    var raised = TextFormat()
    raised.script = .superscript
    var colored = TextFormat()
    colored.color = NamedColor.text[0].color
    colored.highlight = NamedColor.highlight[0].color
    var link = TextFormat()
    link.link = "https://example.com"
    var blocks: [Block] = [.paragraph(Paragraph([Run("plain "), Run("bold", bold), Run("2", raised), Run("red", colored), Run("site", link)]))]
    for (kind, indent) in [(ListKind.numbered, 0), (.numbered, 1), (.bulleted, 0), (.checklist, 0)] {
        blocks.append(.paragraph(Paragraph("item", format: ParagraphFormat(indent: indent, list: ListItem(kind, isChecked: kind == .checklist)))))
    }
    var cell = CellFormat()
    cell.background = NamedColor.highlight[1].color
    blocks.append(.table(Table(cells: [[Cell([Paragraph("a"), Paragraph("b")], format: cell), Cell([Paragraph("c")])]])))
    blocks.append(.paragraph(Paragraph("end")))
    return RichDocument(blocks)
}

@MainActor
@Test func richTextSurvivesARoundTrip() throws {
    let data = try #require(RichTextFile.data(for: sample()))
    let imported = try #require(try RichTextFile.converter.read?(data))
    #expect(imported.leftOut.isEmpty)
    let new = imported.document.paragraphs.map(\.paragraph), old = sample().paragraphs.map(\.paragraph)
    #expect(new.map(\.text) == old.map(\.text))
    #expect(new.map(\.format) == old.map(\.format))
    let runs = new[0].runs
    #expect(runs.map(\.text) == ["plain ", "bold", "2", "red", "site"])
    #expect(runs[1].format.bold == true && runs[1].format.fontName == "Georgia" && runs[1].format.fontSize == 20)
    #expect(runs[2].format.script == .superscript && runs[2].format.fontSize == nil)
    #expect(runs[3].format.highlight != nil && abs((runs[3].format.color?.red ?? 0) - 217 / 255) < 0.02)
    #expect(runs[4].format.link?.hasPrefix("https://example.com") == true)
    #expect(runs[0].format.color == nil)
    #expect(imported.document.table(at: 5)?.rows[0][0].format.background != nil)
}

@MainActor
@Test func lineBreaksInRichTextStartNewParagraphs() throws {
    let text = #"{\rtf1\ansi one\line {\b two}\par\par three\page four\page\par\page five}"#
    let imported = try #require(try RichTextFile.converter.read?(Data(text.utf8)))
    let paragraphs = imported.document.paragraphs.map(\.paragraph)
    #expect(paragraphs.map(\.text) == ["one", "two", "", "three", "four", "five"])
    #expect(paragraphs[1].runs.map(\.format.bold) == [true])
}

/// Rich text has a single kind of marker for each level of a list.
@MainActor
@Test func nestedItemsKeepTheirKindInRichText() throws {
    let kinds = [ListItem(.bulleted), ListItem(.numbered), ListItem(.checklist), ListItem(.checklist, isChecked: true)]
    let items = kinds.flatMap { kind in (0..<3).map { ParagraphFormat(indent: $0, list: kind) } }
    for first in items { for second in items { for third in items {
        let formats = [first, second, third]
        let data = try #require(RichTextFile.data(for: RichDocument(formats.map { .paragraph(Paragraph("x", format: $0)) })))
        let new = try #require(try RichTextFile.converter.read?(data)).document.paragraphs.map(\.paragraph.format)
        #expect(new.map(\.list) == formats.map(\.list) && new.map(\.indent) == formats.map(\.indent))
    } } }
}

/// Markers are typed text in these files, and macOS takes them out again.
@MainActor
@Test(arguments: [ListKind.bulleted, .numbered, .checklist])
func tabsInListItemsAreNotMarkers(kind: ListKind) throws {
    let format = ParagraphFormat(list: ListItem(kind)), texts = ["Name:\tJohn", "\tMilk", "a\tb\tc"]
    let data = try #require(RichTextFile.data(for: RichDocument(texts.map { .paragraph(Paragraph($0, format: format)) })))
    let paragraphs = try #require(try RichTextFile.converter.read?(data)).document.paragraphs.map(\.paragraph)
    #expect(paragraphs.map(\.text) == texts)
    #expect(paragraphs.map(\.format.list?.kind) == [kind, kind, kind])
}

@MainActor
@Test func copyingAndPastingRichText() throws {
    let session = EditorSession(document: sample())
    let controller = EditorViewController(session: session)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    let pasteboard = NSPasteboard(name: .init("tbird-test-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    session.perform(.selectAll)
    #expect(view.writeSelection(to: pasteboard, types: [.rtf, .string]))
    let other = EditorSession()
    let otherController = EditorViewController(session: other)
    let target = try #require((otherController.view as? NSScrollView)?.documentView as? EditorTextView)
    #expect(target.readSelection(from: pasteboard, type: .rtf))
    #expect(other.document.text == session.document.text)
    #expect(target.string == other.document.text)
    withExtendedLifetime((controller, otherController)) {}
}

@Test func plainTextTypesOutMarkers() throws {
    let data = try #require(try PlainTextFile.converter.write?(sample()))
    #expect(String(decoding: data, as: UTF8.self) == "plain bold2redsite\n1. item\n    a. item\n• item\n☑ item\na b\tc\nend")
    let read = try #require(PlainTextFile.converter.read)
    #expect(try read(Data("caf\u{e9}\r\nb".utf8)).document.text == "café\nb")
    #expect(try read(Data()).document == RichDocument())
}

@MainActor
@Test func pdfHoldsTheWholeDocument() throws {
    let long = sample().blocks + (0..<150).map { .paragraph(Paragraph("Line \($0)")) }
    let pdf = try #require(PDFDocument(data: DocumentPrinter.pdf(for: RichDocument(long))))
    #expect(pdf.pageCount > 2 && pdf.pageCount < 10)
    let text = try #require(pdf.string)
    for expected in ["plain bold", "end", "Line 0", "Line 75", "Line 149"] { #expect(text.contains(expected), "\(expected)") }
    #expect(text.components(separatedBy: "Line ").count == 151)
}

/// The app adds formats such as web pages, which the editor itself knows nothing about.
@MainActor
@Test func addedFormatsArePastedAndCopied() throws {
    let format = DocumentConverter(
        title: "Test", typeIdentifier: "public.html", fileExtension: "html",
        read: { data in
            var bold = TextFormat()
            bold.bold = true
            return ImportedDocument(data.isEmpty ? RichDocument() : RichDocument([.paragraph(Paragraph([Run(String(decoding: data, as: UTF8.self), bold)]))]))
        },
        write: { Data("copied \($0.text)".utf8) }
    )
    let session = EditorSession(document: RichDocument(text: "x"))
    let controller = EditorViewController(session: session, clipboardFormats: [format])
    let view = controller.textView
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    session.perform(.selectAll)
    #expect(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
    #expect(pasteboard.string(forType: .html) == "copied x")

    pasteboard.declareTypes([.html, .string], owner: nil)
    pasteboard.setString("web", forType: .html)
    pasteboard.setString("plain", forType: .string)
    #expect(view.readSelection(from: pasteboard))
    #expect(session.document.text == "web")
    #expect(session.document.paragraphs[0].paragraph.runs[0].format.bold == true)

    // Nothing useful in the added format, so the plain text is used.
    session.perform(.selectAll)
    pasteboard.setData(Data(), forType: .html)
    #expect(view.readSelection(from: pasteboard))
    #expect(session.document.text == "plain")
}

@MainActor
@Test func richTextKeepsFontWeights() throws {
    func copied(_ weight: FontWeight, _ font: String?) throws -> TextFormat? {
        var format = TextFormat()
        format.fontWeight = weight
        format.fontName = font
        let data = try #require(RichTextFile.data(for: RichDocument([.paragraph(Paragraph([Run("a", format)]))])))
        return try RichTextFile.converter.read?(data).document.paragraphs[0].paragraph.runs[0].format
    }
    #expect(try copied(.light, nil)?.fontWeight == .light)
    #expect(try copied(.medium, nil)?.fontWeight == .medium)
    #expect(try copied(.semibold, nil)?.bold == true)
    #expect(try copied(.medium, "Avenir Next")?.fontWeight == .medium)
    #expect(try copied(.semibold, "Avenir Next")?.fontWeight == .semibold)
    #expect(try copied(.bold, "Avenir Next")?.bold == true)
    #expect(try copied(.regular, "Avenir Next")?.fontWeight == nil)
}
