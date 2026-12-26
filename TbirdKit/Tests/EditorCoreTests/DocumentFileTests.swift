import Foundation
import Testing
@testable import EditorCore

@Suite struct DocumentFileTests {
    private func sample() -> RichDocument {
        var text = TextFormat()
        text.bold = true
        text.color = DocumentColor(red: 1, green: 0.5, blue: 0)
        text.link = "https://example.com/a?b=c"
        text.script = .superscript
        var paragraph = ParagraphFormat(style: .heading2, indent: 2, list: ListItem(.checklist, isChecked: true))
        paragraph.alignment = .center
        paragraph.lineSpacing = 1.5
        var table = Table(cells: [[Cell([Paragraph("a"), Paragraph("b")]), Cell()], [Cell([Paragraph("c")])]], columnWidths: [0.3, 0.7])
        table.setRowHeight(40, row: 1)
        table.rows[0][0].format.background = DocumentColor(red: 0, green: 0, blue: 1)
        return RichDocument([.paragraph(Paragraph([Run("Plain 👋 "), Run("styled", text)], format: paragraph)), .table(table)])
    }

    @Test func savesAndOpensEverything() throws {
        let document = sample()
        #expect(try DocumentFile.document(from: DocumentFile.data(for: document)) == document)
    }

    /// Files people have already saved must keep opening. Never change this text. Add new ones.
    @Test func opensVersion1() throws {
        let file = """
        {"version":1,"blocks":[{"paragraph":{"runs":[{"text":"Hi","format":{"bold":true}}],"format":{"style":"title","indent":0}}},\
        {"table":{"rows":[[{"paragraphs":[{"runs":[],"format":{"style":"normal","indent":0}}],\
        "format":{"borderWidth":1,"padding":6,"verticalAlignment":"top"}}]],"columnWidths":[1],"rowHeights":[0]}}]}
        """
        let document = try DocumentFile.document(from: Data(file.utf8))
        #expect(document.text == "Hi\n\n")
        #expect(document.paragraphs[0].paragraph.format.style == .title)
    }

    @Test func refusesFilesItCannotRead() {
        #expect(throws: DocumentFile.ReadError.newerVersion) { try DocumentFile.document(from: Data(#"{"version":99}"#.utf8)) }
        #expect(throws: DocumentFile.ReadError.damaged) { try DocumentFile.document(from: Data("hello".utf8)) }
        #expect(throws: DocumentFile.ReadError.damaged) { try DocumentFile.document(from: Data()) }
        #expect(throws: DocumentFile.ReadError.damaged) { try DocumentFile.document(from: Data(#"{"version":1,"blocks":[{}]}"#.utf8)) }
    }

    @Test func repairsContentThatBreaksTheRules() throws {
        let file = """
        {"version":1,"blocks":[{"paragraph":{"runs":[{"text":"a\\nb","format":{}}],"format":{"style":"normal","indent":99}}},\
        {"table":{"rows":[],"columnWidths":[],"rowHeights":[]}}]}
        """
        let document = try DocumentFile.document(from: Data(file.utf8))
        #expect(document.text == "a b\n\n")
        #expect(document.text.utf16.count == document.length)
        #expect(document.paragraphs[0].paragraph.format.indent == ParagraphFormat.maximumIndent)
    }

    /// Exporting such values to other formats would crash.
    @Test func keepsSizesFromFilesWithinLimits() throws {
        let file = """
        {"version":1,"blocks":[\
        {"paragraph":{"runs":[{"text":"a","format":{"fontSize":1e300,"letterSpacing":-1e300}}],\
        "format":{"style":"normal","indent":-3,"lineSpacing":1e300,"spaceBefore":-5,"spaceAfter":1e300}}},\
        {"table":{"rows":[[{"paragraphs":[],"format":{"borderWidth":1e300,"padding":-1,"verticalAlignment":"top"}}]],\
        "columnWidths":[1e300],"rowHeights":[1e300]}}]}
        """
        let document = try DocumentFile.document(from: Data(file.utf8)), paragraph = document.paragraphs[0].paragraph
        #expect(paragraph.runs[0].format.fontSize == 400 && paragraph.runs[0].format.letterSpacing == -100)
        #expect(paragraph.format.lineSpacing == 10 && paragraph.format.spaceBefore == 0 && paragraph.format.spaceAfter == 500 && paragraph.format.indent == 0)
        let table = try #require(document.table(at: 1))
        #expect(table.rows[0][0].format.borderWidth == 20 && table.rows[0][0].format.padding == 0)
        #expect(table.columnWidths == [1] && table.rowHeights == [2000])
    }
}
