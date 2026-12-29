import Foundation
import Testing
@testable import EditorCore

/// Runs long rows of random commands, and checks what has to be true whatever someone does. A failure names
/// its seed, which always gives the same documents and commands.
@MainActor @Suite struct RandomCommandsTests {
    @Test(arguments: 0..<6) func anyCommandsKeepTheDocumentWhole(part: Int) throws {
        for seed in part * 1000..<part * 1000 + 60 {
            var random = RandomContent(seed: seed)
            let undoManager = UndoManager()
            undoManager.groupsByEvent = false
            let start = random.document(blocks: 5), session = EditorSession(document: start, undoManager: undoManager)
            for _ in 0..<40 {
                let command = random.command(for: session)
                let before = (document: session.document, selection: session.selection), applies = session.canPerform(command)
                if random.one(in: 12), command != .undo, command != .redo {
                    try? session.performAsOneStep {
                        session.perform(command)
                        session.perform(.insertText("x"))
                        throw CancellationError()
                    }
                    #expect(session.document == before.document && session.selection == before.selection, "seed \(seed): failed step with \(command)")
                    continue
                }
                #expect(session.perform(command) == applies, "seed \(seed): \(command)")
                if !applies { #expect(session.document == before.document, "seed \(seed): \(command)") }
                try #require(problem(in: session) == nil, "seed \(seed): \(command)")
            }
            let end = session.document
            #expect(try DocumentFile.document(from: DocumentFile.data(for: end)) == end, "seed \(seed): saving")
            while session.perform(.undo) {}
            #expect(session.document == start, "seed \(seed): undo")
            while session.perform(.redo) {}
            let last = session.document
            while session.perform(.undo) {}
            #expect(session.document == start, "seed \(seed): undo after redo")
            while session.perform(.redo) {}
            #expect(session.document == last, "seed \(seed): redo")
        }
    }

    private func problem(in session: EditorSession) -> String? {
        let document = session.document
        guard case .paragraph = document.blocks.last else { return "No paragraph at the end" }
        for item in document.paragraphs {
            if item.paragraph.text.contains(where: \.isNewline) { return "A line break inside a paragraph" }
            if item.paragraph.runs.contains(where: \.text.isEmpty) { return "An empty run" }
            if item.length != item.paragraph.text.utf16.count { return "A wrong length" }
        }
        guard session.selection.lowerBound >= 0, session.selection.upperBound <= document.length else { return "A selection outside the text" }
        for position in [session.selection.lowerBound, session.selection.upperBound] {
            let item = document.paragraph(at: position), text = item.paragraph.text
            if String.Index(utf16Offset: position - item.start, in: text).samePosition(in: text.unicodeScalars) == nil { return "A cursor inside a character" }
        }
        return nil
    }
}

/// Makes up documents and commands. The same seed always gives the same ones.
private struct RandomContent {
    private struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    private var generator: Generator
    private static let pieces = [
        "a", "word ", " ", "  ", "The end. ", "Is it? Yes! ", "é", "e\u{301}", "日本語。", "😀", "👩‍👩‍👧", "🇫🇷🇩🇪", "\t", "\u{a0}", "“q” ", "ß", "ﬁ", "İ",
        "it's ", "Dr. Who ", "-", "1. ", "\u{200d}", "\u{fe0f}", "\u{301}", "ก็", "नि", "\u{ad}",
    ]

    init(seed: Int) { generator = Generator(state: UInt64(seed) &* 7919 &+ 13) }

    mutating func one(in count: Int) -> Bool { Int.random(in: 0..<count, using: &generator) == 0 }
    private mutating func number(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &generator) }
    private mutating func any<T>(_ choices: [T]) -> T { choices.randomElement(using: &generator)! }
    private mutating func list<T>(_ range: ClosedRange<Int>, _ item: (inout Self) -> T) -> [T] { (0..<number(range)).map { _ in item(&self) } }
    private mutating func text(_ count: ClosedRange<Int> = 0...3) -> String { list(count) { $0.any(Self.pieces) }.joined() }

    private mutating func textFormat() -> TextFormat {
        var format = TextFormat()
        if one(in: 3) { format.bold = one(in: 2) }
        if one(in: 4) { format.italic = true }
        if one(in: 6) { format.fontSize = 20 }
        if one(in: 6) { format.link = any(["https://example.com", "#first", "#second"]) }
        return format
    }

    private mutating func paragraph() -> Paragraph {
        var format = ParagraphFormat()
        switch number(0...7) {
        case 0:
            format.style = any([.title, .heading1, .heading3])
            if one(in: 2) { format.anchor = any(["first", "second"]) }
        case 1, 2:
            format.list = ListItem(any(ListKind.allCases))
            format.indent = number(0...3)
        case 3: format.alignment = .center
        default: break
        }
        return Paragraph(list(0...3) { Run($0.text(), $0.textFormat()) }, format: format)
    }

    mutating func document(blocks: Int) -> RichDocument {
        RichDocument(list(1...blocks) { random in
            guard random.one(in: 5) else { return .paragraph(random.paragraph()) }
            let columns = random.number(1...3)
            return .table(Table(cells: random.list(1...3) { $0.list(columns...columns) { Cell($0.list(1...2) { $0.paragraph() }) } }))
        })
    }

    /// A place where the cursor can be, so not inside a character.
    private mutating func position(in document: RichDocument) -> Int {
        let position = number(0...document.length), item = document.paragraph(at: position)
        guard position > item.start, position < item.end else { return position }
        return item.start + (item.paragraph.text as NSString).rangeOfComposedCharacterSequence(at: position - item.start).location
    }

    private mutating func positions(_ count: Int, in document: RichDocument) -> [Int] {
        (0..<count).map { _ in position(in: document) }.sorted()
    }

    @MainActor mutating func command(for session: EditorSession) -> EditorCommand {
        let document = session.document, blocks = document.blocks.count
        let ends = positions(2, in: document), range = one(in: 2) ? Range(at: ends[0]) : ends[0]..<ends[1]
        let direction = any(Direction.allCases), unit = any(TextUnit.allCases), count = number(1...3)
        switch number(0...46) {
        case 0...6: return .select(range)
        case 7: return .selectAll
        case 8:
            let larger = any(TextUnit.allCases)
            return .selectUnit(unit, any([.current, .previous(count), .next(count), .first(count, of: larger), .last(count, of: larger), .number(count, of: larger, fromEnd: count % 2 == 0)]))
        case 9: return .move(direction, unit, extending: one(in: 2))
        case 10: return .moveToEdge(direction, unit, extending: one(in: 2))
        case 11: return any([.moveToHeading(direction), .collapseSelection(direction), .moveToCell(direction)])
        case 12...15: return .insertText(text())
        case 16: return .insertText("a\nb")
        case 17, 18: return .insertParagraph
        case 19: return .insertContent(self.document(blocks: 3), addingSpaces: one(in: 2))
        case 20: return .insertPlainText(text() + "\r\n" + text(), matchingDestination: one(in: 2), addingSpaces: one(in: 2))
        case 21...24: return .delete(direction, unit, closingGap: one(in: 2))
        case 25, 26:
            let places = positions(6, in: document)
            return .replaceText([0, 2, 4].map { TextReplacement(places[$0]..<places[$0 + (one(in: 2) ? 1 : 0)], with: one(in: 3) ? "" : text() + (one(in: 4) ? "\n" : "")) })
        case 27:
            let places = [number(0...blocks), number(0...blocks), number(0...blocks), number(0...blocks)].sorted()
            guard places[1] < places[2] else { return .replaceBlocks([]) }
            return .replaceBlocks([
                BlockReplacement(places[2]..<places[3], with: self.document(blocks: 2).blocks),
                BlockReplacement(places[0]..<places[1], with: one(in: 2) ? [] : self.document(blocks: 1).blocks),
            ])
        case 28, 29: return .moveSelection(to: ends[0])
        case 30: return .find(FindQuery(any(["a", "the", "é", "word", " "])), direction)
        case 31: return .replaceAll(FindQuery(any(["a", "e", "word", " "])), with: text())
        case 32: return .changeCase(any(LetterCase.allCases))
        case 33, 34: return .undo
        case 35: return .redo
        case 36: return .toggle(any(TextToggle.allCases))
        case 37: return any([.formatText(.clear), .formatText(.fontSize(30)), .formatTyping(textFormat())])
        case 38: return .formatPlaces([range], [.text(.bold(one(in: 2))), .paragraph(.style(.heading2))])
        case 39: return any([.setLink(nil), .setLink("example.com"), .addLink("example.com", to: range)])
        case 40: return .writeLink(any([nil, "", "new text", "two\nlines"]), to: any([nil, .address("example.com"), .heading(at: document.outline.randomElement(using: &generator)?.position ?? 0)]))
        case 41: return any([.copyStyles, .pasteStyles])
        case 42: return .formatParagraphs(any([.style(.heading1), .style(.normal), .indent(by: 1), .indent(by: -1), .alignment(.right)]))
        case 43: return any([.toggleChecked, .toggleList(any(ListKind.allCases))])
        case 44: return .insertTable(rows: count, columns: number(1...3))
        case 45: return any([.insertTableRow(.before), .insertTableRow(.after), .insertTableColumn(.before), .insertTableColumn(.after)])
        default: return any([.deleteTableRows, .deleteTableColumns, .deleteTable])
        }
    }
}
