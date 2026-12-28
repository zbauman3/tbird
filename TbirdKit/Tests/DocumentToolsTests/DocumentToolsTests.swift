@testable import EditorCore
import Foundation
import MarkdownFormat
import MCPServer
import Testing
@testable import DocumentTools

@MainActor
private final class Library: DocumentLibrary {
    var documents: [OpenDocument] = []

    func fontFamily(named name: String) -> String? { name.lowercased() == "georgia" ? "Georgia" : nil }

    func create(named name: String, _ content: RichDocument) -> OpenDocument? {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let document = OpenDocument(id: "document-\(documents.count + 1)", name: name, session: EditorSession(document: content, undoManager: undoManager))
        documents.insert(document, at: 0)
        return document
    }
}

private func text(_ change: (inout TextFormat) -> Void) -> TextFormat {
    var format = TextFormat()
    change(&format)
    return format
}

private func paragraph(_ runs: Run..., style: NamedStyle = .normal, change: (inout ParagraphFormat) -> Void = { _ in }) -> Block {
    var format = ParagraphFormat(style: style)
    change(&format)
    return .paragraph(Paragraph(runs, format: format))
}

@MainActor
@Suite struct DocumentToolsTests {
    private let library = Library()
    private let tools: DocumentTools
    private let red = text { $0.color = DocumentColor(red: 1, green: 0, blue: 0); $0.fontName = "Georgia" }

    init() { tools = DocumentTools(library: library, format: MarkdownFile.converter) }

    private func open(_ blocks: Block...) -> EditorSession {
        library.create(named: "Letter", RichDocument(blocks))!.session
    }

    private func edit(_ old: String, _ new: String, all: Bool = false) async -> ToolResult {
        await tools.call(ToolCall("edit_document", ["document": "document-1", "old_text": .string(old), "new_text": .string(new), "replace_all": .bool(all)]))
    }

    private func rewrite(_ text: String) async -> ToolResult {
        await tools.call(ToolCall("rewrite_document", ["document": "document-1", "text": .string(text)]))
    }

    @Test func everyToolIsAnswered() async {
        for tool in DocumentTools.tools(format: "Markdown") {
            #expect(await tools.call(ToolCall(tool.name)).texts.first?.contains("no tool") != true)
        }
        #expect(await tools.call(ToolCall("nope")).isError)
    }

    @Test func readsDocumentsAndSelections() async {
        #expect(await tools.call(ToolCall("list_documents")) == ToolResult("No documents are open."))
        #expect(await tools.call(ToolCall("read_document")).isError)
        let session = open(paragraph(Run("Plan"), style: .heading1), paragraph(Run("One "), Run("two", text { $0.bold = true })))
        #expect(await tools.call(ToolCall("list_documents")).texts == ["document-1: Letter (3 words, in front)"])
        #expect(await tools.call(ToolCall("read_document")).texts == ["document-1 (Letter).", "# Plan\n\nOne **two**\n"])
        #expect(await tools.call(ToolCall("read_document", ["first_line": 3, "line_count": 1])).texts.last == "One **two**")
        #expect(await tools.call(ToolCall("read_document", ["first_line": 30])).isError)
        session.perform(.select(9..<12))
        #expect(await tools.call(ToolCall("read_selection")).texts.last == "**two**\n")
        session.perform(.select(6..<6))
        #expect(await tools.call(ToolCall("read_selection")).texts.last == "One **two**\n")
        #expect(await tools.call(ToolCall("read_document", ["document": "document-9"])).isError)
    }

    @Test func editsKeepWhatMarkdownCannotShow() async {
        let session = open(
            paragraph(Run("Dear Sam", red), style: .title) { $0.alignment = .center },
            paragraph(),
            paragraph(Run("  I like "), Run("green apples", red), Run(" a lot.")) { $0.lineSpacing = 2 }, paragraph(Run("Bye", red)))
        let before = session.document
        session.perform(.select(session.document.length..<session.document.length))
        #expect(await !edit("green", "**ripe**").isError)
        var bold = red
        bold.bold = true
        #expect(session.document == RichDocument([
            before.blocks[0], before.blocks[1],
            paragraph(Run("  I like "), Run("ripe", bold), Run(" apples", red), Run(" a lot.")) { $0.lineSpacing = 2 }, before.blocks[3],
        ]))
        #expect(session.selection == session.document.length..<session.document.length, "The cursor stays with its text")
        #expect(session.undoManager.undoActionName == "AI Edit")
        session.perform(.undo)
        #expect(session.document == before)
        #expect(!session.canPerform(.undo), "One call is one step")
    }

    @Test func rewritingKeepsParagraphsThatStay() async {
        let session = open(paragraph(Run("First one here", red)), paragraph(), paragraph(Run("Second", red)), paragraph(Run("Third", red)))
        let blocks = session.document.blocks
        #expect(await !rewrite("A new start\n\nFirst one there\n\nThird\n\nThe end").isError)
        #expect(session.document.blocks == [paragraph(Run("A new start")), paragraph(Run("First one there", red)), paragraph(), blocks[3], paragraph(Run("The end"))])
        #expect(await rewrite("A new start\n\nFirst one there\n\nThird\n\nThe end").texts[0].hasPrefix("Nothing changed"))
        #expect(await !rewrite("").isError)
        #expect(session.document.text.trimmingCharacters(in: .newlines) == "")
        #expect(await !rewrite("Again").isError)
        #expect(session.document == RichDocument(text: "Again"))
    }

    @Test func fillsInAnEmptyListItem() async {
        let session = open(paragraph(Run("To do")), paragraph(), paragraph() { $0.list = ListItem(.checklist) })
        #expect(await !edit("- [ ] ", "- [ ] Water the plants\n- [ ] Call Ana").isError)
        #expect(session.document.paragraphs.map(\.paragraph.text) == ["To do", "Water the plants", "Call Ana", ""])
        #expect(session.document.paragraphs.map { $0.paragraph.format.list?.kind } == [nil, .checklist, .checklist, nil])
    }

    /// Text that comes out of the format a little different must not be taken for new text.
    @Test func removesTextThatTheFormatShowsDifferently() {
        let old = RichDocument([paragraph(), paragraph(Run("a_b")), paragraph(), paragraph(Run("c"))])
        let shown = RichDocument([paragraph(Run("x")), paragraph(Run("c"))])
        for (edited, text) in [(RichDocument(text: "c"), "\nc"), (RichDocument(text: "new\nc"), "\nnew\n\nc"), (RichDocument(text: "x\nd"), "\na_b\n\nd")] {
            var selection = 0..<0, document = old
            document.replaceBlocks(FormatMerge.changes(to: old, shown: shown, edited: edited), keeping: &selection)
            #expect(document.text == text, "\(edited.text.debugDescription)")
        }
    }

    @Test func tablesKeepTheirLook() async {
        var gray = CellFormat()
        gray.background = DocumentColor(red: 0.5, green: 0.5, blue: 0.5)
        let rows = [["Plant", "When"], ["Peas", "May"]].map { $0.map { Cell([Paragraph([Run($0, red)])], format: gray) } }
        let session = open(.table(Table(cells: rows, columnWidths: [0.7, 0.3], rowHeights: [40, 20])), paragraph(Run("End")))
        #expect(await !edit("| Peas | May |", "| Peas | June |\n| Corn | July |").isError)
        guard case .table(let table) = session.document.blocks[0] else { return #expect(Bool(false)) }
        #expect(table.rows.map { $0.map { $0.paragraphs[0].text } } == [["Plant", "When"], ["Peas", "June"], ["Corn", "July"]])
        #expect(table.rows[1][1].paragraphs[0].runs[0].format == red)
        #expect(table.rows.joined().allSatisfy { $0.format == gray })
        #expect(table.columnWidths[0] == 0.7 && table.rowHeights == [40, 20, 0])
        #expect(table.rows[0][0].paragraphs[0].runs[0].format == red, "Markdown shows headings in bold, but they were not made bold")
    }

    @Test func listsAndChecksCanChange() async {
        let session = open(
            paragraph(Run("Milk")) { $0.list = ListItem(.checklist, markerColor: DocumentColor(red: 1, green: 0, blue: 0)) },
            paragraph(Run("Eggs")) { $0.list = ListItem(.checklist) })
        #expect(await !edit("- [ ] Milk", "- [x] Milk\n- [ ] Bread").isError)
        let found = session.document.paragraphs.map(\.paragraph)
        #expect(found.map(\.text) == ["Milk", "Bread", "Eggs"])
        #expect(found.map { $0.format.list?.isChecked } == [true, false, false])
        #expect(found[0].format.list?.markerColor != nil)
    }

    @Test func unclearEditsAreRefused() async {
        let session = open(paragraph(Run("one one")))
        #expect(await edit("two", "x").isError)
        #expect(await edit("one", "x").isError)
        #expect(await edit("", "x").isError)
        #expect(await tools.call(ToolCall("edit_document", ["old_text": "one one", "new_text": "x"])).isError, "Changes have to name the document")
        #expect(session.document.text == "one one")
        #expect(await !edit("one", "x", all: true).isError)
        #expect(session.document.text == "x x")
    }

    private func format(_ properties: [String: JSON]) async -> ToolResult {
        await tools.call(ToolCall("format_document", properties.merging(["document": "document-1"]) { $1 }))
    }

    @Test func formatsPlacesWithoutMovingTheCursor() async {
        let session = open(paragraph(Run("Plan"), style: .heading1), paragraph(Run("One two one")), paragraph(Run("Next"), style: .heading2))
        session.perform(.select(6..<6))
        #expect(await !format(["paragraphs": "headings", "color": "Blue", "alignment": "center"]).isError)
        #expect(await !format(["text": "two", "font": "georgia", "font_size": 20.5, "bold": true, "highlight": "#FFEE80"]).isError)
        let found = session.document.paragraphs.map(\.paragraph)
        #expect([0, 2].allSatisfy { found[$0].runs[0].format.color == NamedColor.text[5].color && found[$0].format.alignment == .center })
        #expect(found[1].format.alignment == nil)
        #expect(found[1].runs.map(\.text) == ["One ", "two", " one"])
        #expect(found[1].runs[1].format == text { $0.fontName = "Georgia"; $0.fontSize = 20.5; $0.bold = true; $0.highlight = DocumentColor(hex: "FFEE80") })
        #expect(session.selection == 6..<6)
        #expect(await format(["paragraphs": "headings", "color": "blue"]).texts[0].hasPrefix("Nothing changed"))
        session.perform(.undo)
        #expect(session.document.paragraphs[1].paragraph.runs.count == 1, "One call is one step")
    }

    @Test func formatsStylesListsAndSelections() async {
        let session = open(paragraph(Run("Milk", red)), paragraph(Run("Eggs")))
        #expect(await !format(["paragraphs": "all", "list": "checklist"]).isError)
        #expect(session.document.paragraphs.allSatisfy { $0.paragraph.format.list?.kind == .checklist })
        session.perform(.select(1..<3))
        #expect(await !format(["paragraphs": "selection", "clear_formatting": true, "italic": true]).isError)
        #expect(session.document.paragraphs[0].paragraph.runs == [Run("M", red), Run("il", text { $0.italic = true }), Run("k", red)])
        #expect(await !format(["text": "Eggs", "style": "heading1", "list": "none"]).isError)
        #expect(session.document.paragraphs[1].paragraph.format == ParagraphFormat(style: .heading1))
    }

    @Test func unclearFormattingIsRefused() async {
        let session = open(paragraph(Run("one one")))
        let bad: [[String: JSON]] = [
            ["bold": true], ["paragraphs": "all"], ["paragraphs": "titles", "bold": true], ["paragraphs": "headings", "bold": true],
            ["text": "one", "bold": true], ["text": "two", "bold": true], ["paragraphs": "all", "bold": "yes"], ["paragraphs": "all", "color": "beige"],
            ["paragraphs": "all", "font": "Nope"], ["paragraphs": "all", "bold": true, "size": 3],
        ]
        for properties in bad { #expect(await format(properties).isError, "\(properties)") }
        #expect(session.document == RichDocument(text: "one one"))
        #expect(await !format(["text": "one", "every_match": true, "bold": true]).isError)
        #expect(session.document.paragraphs[0].paragraph.runs.count == 3)
    }

    private func readFormatting(_ properties: [String: JSON] = [:]) async throws -> [JSON] {
        let result = await tools.call(ToolCall("read_formatting", properties))
        #expect(!result.isError, "\(result.texts)")
        return try result.texts.last!.split(separator: "\n").map { try JSONDecoder().decode(JSON.self, from: Data($0.utf8)) }
    }

    /// "Fruit | Count" over "Pears | 3", between two paragraphs.
    private func openTable() -> EditorSession {
        let table = Table(cells: [["Fruit", "Count"], ["Pears", "3"]].map { $0.map { Cell([Paragraph($0)]) } })
        return open(paragraph(Run("Stock")), .table(table), paragraph(Run("End")))
    }

    @Test func readsHowTextLooks() async throws {
        let session = open(
            paragraph(Run("Plan", red), style: .heading1) { $0.alignment = .center },
            paragraph(Run("One "), Run("two", text { $0.bold = true; $0.highlight = DocumentColor(hex: "FFEE80") })),
            paragraph(Run("Milk"), change: { $0.list = ListItem(.bulleted, markerColor: DocumentColor(hex: "00FF00")); $0.indent = 1 }))
        let all = try await readFormatting()
        #expect(all == [
            ["style": "heading1", "alignment": "center", "parts": [["text": "Plan", "bold": true, "font": "Georgia", "font_size": 24, "color": "#FF0000"]]],
            ["style": "normal", "parts": [["text": "One ", "font_size": 14], ["text": "two", "bold": true, "font_size": 14, "highlight": "#FFEE80"]]],
            ["style": "normal", "list": "bulleted", "indent": 1, "marker_color": "#00FF00", "parts": [["text": "Milk", "font_size": 14]]],
        ])
        #expect(try await readFormatting(["paragraphs": "lists"]) == [all[2]])
        #expect(try await readFormatting(["text": "wo"]) == [["style": "normal", "parts": [["text": "wo", "bold": true, "font_size": 14, "highlight": "#FFEE80"]]]])
        #expect(try await readFormatting(["skip": 2]) == [all[2]])
        #expect(await tools.call(ToolCall("read_formatting", ["skip": 3])).isError)
        #expect(await tools.call(ToolCall("read_formatting", ["size": 3])).isError)
        #expect(!session.undoManager.canUndo, "Reading changes nothing")
        session.perform(.select(5..<7))
        #expect(try await readFormatting(["paragraphs": "selection"]) == [["style": "normal", "parts": [["text": "On", "font_size": 14]]]])
    }

    @Test func longDocumentsAreReadInParts() async throws {
        library.documents = []
        _ = library.create(named: "Long", RichDocument(text: (1...130).map { "Line \($0)" }.joined(separator: "\n")))
        #expect(try await readFormatting().count == 100)
        #expect(await tools.call(ToolCall("read_formatting")).texts[0].contains("set skip to 100"))
        #expect(try await readFormatting(["skip": 100]).count == 30)
    }

    @Test func whatIsReadCanBeGivenToOtherText() async throws {
        let session = open(paragraph(Run("Plan", red), style: .heading1) { $0.alignment = .right; $0.spaceAfter = 9; $0.indent = 2 }, paragraph(Run("Next")))
        guard case .object(var look) = try await readFormatting(["text": "Plan"])[0], case .array(let parts)? = look.removeValue(forKey: "parts"),
              case .object(var part) = parts[0] else { Issue.record("No look"); return }
        part["text"] = "Next"
        #expect(await !format(look.merging(part) { $1 }).isError)
        #expect(session.document.paragraphs[1].paragraph.format == session.document.paragraphs[0].paragraph.format)
        let found = try await readFormatting()
        #expect(found[0]["parts"] == .array(parts))
        #expect(found[1]["parts"] == [.object(part)])
    }

    @Test func formatsTableCells() async throws {
        let session = openTable()
        #expect(await !format(["row": 1, "cell_color": "blue", "bold": true]).isError)
        #expect(await !format(["table": 1, "row": 2, "column": 2, "border_color": "teal", "border_width": 2, "cell_padding": 12, "vertical_alignment": "middle"]).isError)
        let table = try #require(session.document.table(at: 1)), blue = NamedColor.highlight[2].color
        #expect(table.rows.map { $0.map(\.format.background) } == [[blue, blue], [nil, nil]])
        #expect(table.rows.map { $0.map { $0.paragraphs[0].runs[0].format.bold } } == [[true, true], [nil, nil]])
        let last = table.rows[1][1].format
        #expect(last.borderColor == NamedColor.text[4].color && last.borderWidth == 2 && last.padding == 12 && last.verticalAlignment == .middle)
        #expect(session.selection == 0..<0)
        #expect(try await readFormatting(["row": 2, "column": 2]) == [[
            "style": "normal", "table": 1, "row": 2, "column": 2, "border_color": "#00898F", "border_width": 2, "cell_padding": 12, "vertical_alignment": "middle",
            "parts": [["text": "3", "font_size": 14]],
        ]])
        session.perform(.undo)
        #expect(session.document.table(at: 1)?.rows[1][1].format == CellFormat())
        #expect(await !format(["text": "Pears", "cell_color": "#FFEE80"]).isError)
        #expect(session.document.table(at: 1)?.rows[1].map(\.format.background) == [DocumentColor(hex: "FFEE80"), nil])
    }

    @Test func aSelectionOfCellsIsARectangle() async {
        let session = openTable()
        // From "Count" to "3", which passes "Pears" in the text.
        session.perform(.select(12..<25))
        #expect(await !format(["paragraphs": "selection", "cell_color": "green"]).isError)
        let rows = session.document.table(at: 1)!.rows
        #expect(rows.map { $0.map { $0.format.background != nil } } == rows.indices.map { row in session.selectedCells!.rows.contains(row) ? [0, 1].map { session.selectedCells!.columns.contains($0) } : [false, false] })
    }

    @Test func cellsThatAreNotThereAreRefused() async {
        let session = openTable(), before = session.document
        let bad: [[String: JSON]] = [
            ["table": 2, "cell_color": "blue"], ["table": 0, "bold": true], ["row": 3, "bold": true], ["column": 9, "bold": true], ["text": "Stock", "cell_color": "blue"],
            ["paragraphs": "selection", "cell_color": "blue"], ["paragraphs": "selection", "row": 1, "bold": true], ["row": "1", "bold": true], ["row": 1],
        ]
        for properties in bad { #expect(await format(properties).isError, "\(properties)") }
        #expect(session.document == before)
    }

    /// AI apps can only do what people can do in the window.
    @Test func whatTheWindowCannotDoIsRefused() async {
        let session = openTable(), before = session.document
        let bad: [[String: JSON]] = [
            ["small_caps": true], ["font_weight": "light"], ["letter_spacing": 1], ["highlight": "#123456"], ["cell_color": "#123456"],
            ["border_color": "#123456"], ["list": "bulleted", "marker_color": "#123456"], ["border_width": 3], ["cell_padding": 10], ["space_after": 501], ["line_spacing": 0.1],
        ]
        for properties in bad { #expect(await format(properties.merging(["row": 1]) { $1 }).isError, "\(properties)") }
        #expect(session.document == before)
        #expect(await !format(["row": 1, "color": "#123456"]).isError, "Text has a color panel")
    }

    @Test func setsTheRestOfTheLook() async {
        let session = open(paragraph(Run("one one")), paragraph(Run("two")))
        #expect(await !format(["text": "one", "every_match": true, "indent": 2, "list": "bulleted", "marker_color": "red", "underline": true]).isError)
        let found = session.document.paragraphs.map(\.paragraph)
        #expect(found[0].format.indent == 2, "Two matches in one paragraph indent it once")
        #expect(found[0].format.list == ListItem(.bulleted, markerColor: NamedColor.text[0].color))
        #expect(found[0].runs[0].format == text { $0.underline = true })
        #expect(found[1] == Paragraph("two"))
    }

    /// Edits are worked out in the background, so people can write in the meantime.
    @Test func nothingWrittenDuringAnEditGetsLost() async {
        for pause in 0..<8 {
            library.documents = []
            let session = open(paragraph(Run("One two")), paragraph(Run("Three", red)))
            async let result = edit("Three", "Four")
            for _ in 0..<pause { await Task.yield() }
            session.perform(.select(3..<3))
            session.perform(.insertText("!"))
            #expect(await !result.isError)
            #expect(session.document.text == "One! two\nFour")
            #expect(session.document.paragraphs[1].paragraph.runs == [Run("Four", red)])
            session.perform(.undo)
            #expect(session.document.text != "One! two\nFour")
        }
    }

    @Test func aDocumentCanCloseDuringAnEdit() async {
        _ = open(paragraph(Run("One")))
        async let result = edit("One", "Two")
        library.documents = []
        #expect(await result.isError)
    }

    @Test func createsDocumentsAndSaysWhatIsMissing() async {
        let result = await tools.call(ToolCall("create_document", ["name": "New", "text": "# Hi\n\n![cat](cat.png) there"]))
        #expect(result.texts[0].contains("Images"))
        #expect(library.documents[0].name == "New")
        #expect(library.documents[0].session.document.paragraphs[0].paragraph.format.style == .heading1)
    }

    /// Whatever the document looks like, an edit in one place leaves the rest alone.
    @Test func randomEditsOnlyChangeTheirPlace() async throws {
        struct Dice: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                return state ^ (state >> 31)
            }
        }
        for seed in 0..<300 {
            var dice = Dice(state: UInt64(seed))
            let words = ["one", "two.", "a*b", "[z]", "👍🏽", "1.", "# x", "it's", "~~"]
            func sentence() -> [Run] {
                (0..<Int.random(in: 0...4, using: &dice)).map { _ in
                    Run(words.randomElement(using: &dice)! + " ", [TextFormat(), red, text { $0.bold = true }, text { $0.underline = true }].randomElement(using: &dice)!)
                }
            }
            var blocks: [Block] = (0..<8).map { _ in
                var format = ParagraphFormat(style: [.normal, .normal, .title, .heading2].randomElement(using: &dice)!)
                if format.style == .normal { format.list = [nil, ListItem(.bulleted), ListItem(.numbered)].randomElement(using: &dice)! }
                format.alignment = [nil, .center].randomElement(using: &dice)!
                return .paragraph(Paragraph(sentence(), format: format))
            }
            let place = Int.random(in: 0..<8, using: &dice)
            blocks[place] = paragraph(Run("The MARKER is ", red), Run("here", text { $0.italic = true })) { $0.spaceAfter = 9 }
            library.documents = []
            let session = library.create(named: "Random", RichDocument(blocks))!.session
            #expect(await !edit("MARKER", "SIGN").isError)
            blocks[place] = paragraph(Run("The SIGN is ", red), Run("here", text { $0.italic = true })) { $0.spaceAfter = 9 }
            #expect(session.document == RichDocument(blocks), "Seed \(seed)")
        }
    }
}
