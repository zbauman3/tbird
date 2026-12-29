import Foundation
import Testing
@testable import EditorCore

@MainActor
private func session(_ text: String, _ selection: Range<Int>? = nil) -> EditorSession {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let session = EditorSession(document: RichDocument(text: text), undoManager: undoManager)
    session.perform(.select(selection ?? text.utf16.count..<text.utf16.count))
    return session
}

@MainActor
@Suite struct EditingTests {
    @Test func theNextTypedTextKeepsTheLookThatIsShown() {
        let s = session("one two", 4..<7)
        s.perform(.formatText(.bold(true)))
        var shown = false
        s.observe { _ in shown = s.isOn(.bold) }
        s.perform(.delete(.backward, .character))
        #expect(shown, "Whoever follows the session has to hear about it")
        s.perform(.toggle(.italic))
        s.perform(.formatParagraphs(.alignment(.center)))
        s.perform(.formatParagraphs(.alignment(.center)))
        #expect(s.isOn(.bold) && s.isOn(.italic))
        s.perform(.insertText("x"))
        #expect(s.document.paragraphs[0].paragraph.runs.last?.format.italic == true)
    }

    @Test func deletedLinksDoNotGoOn() {
        let s = session("see here now", 4..<8)
        s.perform(.setLink("https://example.com"))
        s.perform(.select(6..<6))
        s.perform(.delete(.backward, .character))
        s.perform(.insertText("e"))
        #expect(s.document.linkRange(at: 5) == 4..<8, "Inside a link, it stays one")
        s.perform(.select(4..<8))
        s.perform(.delete(.backward, .character))
        s.perform(.insertText("x"))
        #expect(s.document == RichDocument(text: "see x now"))
    }

    @Test func typingIsOneUndoStepUntilTheCursorMoves() {
        let s = session("")
        for letter in ["a", "b", "c"] { s.perform(.insertText(letter)) }
        s.perform(.select(0..<0))
        s.perform(.insertText("x"))
        #expect(s.document.text == "xabc")
        s.perform(.undo)
        #expect(s.document.text == "abc")
        s.perform(.undo)
        #expect(s.document.text == "")
        s.perform(.redo)
        s.perform(.redo)
        #expect(s.document.text == "xabc")
        #expect(!s.canPerform(.redo))
    }

    @Test func typingAfterAStepThatChangedNothingCanBeUndone() {
        let s = session("a", 0..<1)
        s.performAsOneStep {
            s.perform(.delete(.backward, .character))
            s.perform(.insertText("a"))
        }
        #expect(!s.canPerform(.undo))
        s.perform(.insertText("b"))
        #expect(s.document.text == "ab" && s.canPerform(.undo))
    }

    @Test func aStepThatFailsChangesNothing() {
        struct Failure: Error {}
        let s = session("one two", 0..<3)
        s.perform(.formatText(.italic(true)))
        let before = s.document
        var events = 0
        s.observe { _ in events += 1 }
        #expect(throws: Failure.self) {
            try s.performAsOneStep {
                s.perform(.formatText(.bold(true)))
                s.perform(.select(4..<7))
                s.perform(.delete(.backward, .character))
                throw Failure()
            }
        }
        #expect(s.document == before && s.selection == 0..<3)
        #expect(events == 4, "Whoever follows the session has to hear that it went back")
        s.perform(.undo)
        #expect(s.document == RichDocument(text: "one two"))
    }

    @Test func savingSplitsTypingIntoSteps() {
        let s = session("")
        s.perform(.insertText("a"))
        s.endTyping()
        s.perform(.insertText("b"))
        s.perform(.undo)
        #expect(s.document.text == "a")
    }

    @Test func insertedLineBreaksMakeParagraphs() {
        let s = session("ad", 1..<1)
        s.perform(.insertText("b\nc"))
        #expect(s.document.text == "ab\ncd")
        #expect(s.document.blocks.count == 2)
        #expect(s.selection == 4..<4)
    }

    @Test func deletingAcrossParagraphsJoinsThem() {
        let s = session("one\ntwo\nthree", 2..<9)
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "onhree")
        #expect(s.selection == 2..<2)
    }

    @Test(arguments: [
        ("one two three", 4..<7, "one three", 4), ("one two three", 0..<3, "two three", 0), ("one two three", 8..<13, "one two", 7),
        ("one two.", 4..<7, "one.", 3), ("one\ntwo three", 4..<7, "one\nthree", 4), ("one\ntwo", 4..<7, "one\n", 4),
        ("One. Two. Three.", 5..<10, "One. Three.", 5), ("one two three", 5..<6, "one to three", 5), ("one-two three", 4..<7, "one- three", 4),
    ])
    func deletingWordsCanCloseTheGap(text: String, range: Range<Int>, result: String, cursor: Int) {
        let s = session(text, range)
        s.perform(.delete(.backward, .character, closingGap: true))
        #expect(s.document.text == result)
        #expect(s.selection == cursor..<cursor)
        s.perform(.undo)
        #expect(s.document.text == text)
    }

    @Test func deletingRemovesWholeEmoji() {
        let s = session("a👨‍👩‍👧")
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "a")
    }

    @Test func manyBlankLinesAreNoProblem() {
        let count = 200_000, s = session("word" + String(repeating: "\n", count: count) + "end", 4 + count..<4 + count)
        s.perform(.move(.backward, .word, extending: false))
        #expect(s.selection == 0..<0)
        s.perform(.move(.forward, .word, extending: false))
        #expect(s.selection == 4..<4)
        s.perform(.move(.forward, .word, extending: false))
        #expect(s.selection.lowerBound == s.document.length)
    }

    @Test func returnAfterHeadingGivesNormalText() {
        let s = session("Title")
        s.perform(.formatParagraphs(.style(.heading1)))
        s.perform(.insertParagraph)
        let styles = s.document.paragraphs.map(\.paragraph.format.style)
        #expect(styles == [.heading1, .normal])
    }

    @Test func dictatedLineBreakAlsoEndsAHeading() {
        let s = session("Title")
        s.perform(.formatParagraphs(.style(.heading1)))
        s.perform(.insertText("\n"))
        #expect(s.document.paragraphs.map(\.paragraph.format.style) == [.heading1, .normal])
    }

    @Test func returnInsideHeadingKeepsHeading() {
        let s = session("Title", 2..<2)
        s.perform(.formatParagraphs(.style(.heading1)))
        s.perform(.insertParagraph)
        #expect(s.document.paragraphs.map(\.paragraph.format.style) == [.heading1, .heading1])
    }

    @Test func replacingTextKeepsTheCursorInPlace() {
        let s = session("teh cat")
        s.perform(.replaceText([TextReplacement(0..<3, with: "those")]))
        #expect(s.document.text == "those cat")
        #expect(s.selection == 9..<9)
    }

    @Test func movingTextIsOneUndoStep() {
        let s = session("one two three", 0..<4)
        s.perform(.moveSelection(to: 8))
        #expect(s.document.text == "two one three")
        #expect(s.selectedText == "one ")
        s.perform(.moveSelection(to: 0))
        #expect(s.document.text == "one two three")
        #expect(s.selection == 0..<4)
        s.perform(.undo)
        #expect(s.document.text == "two one three")
    }

    @Test func copiedContentKeepsFormattingAndTables() {
        let s = session("one\ntwo", 1..<3)
        s.perform(.toggle(.bold))
        s.perform(.select(3..<3))
        s.perform(.insertTable(rows: 1, columns: 2))
        s.perform(.selectAll)
        let copy = s.document.content(in: s.selection)
        #expect(copy.table(at: 1) != nil)
        let other = session("x")
        other.perform(.insertContent(copy))
        #expect(other.document.text == "x" + copy.text)
        #expect(other.document.paragraphs[0].paragraph.runs.last?.format.bold == true)
    }

    @Test func outOfRangeSelectionIsClamped() {
        let s = session("abc")
        s.perform(.select(2..<99))
        #expect(s.selection == 2..<3)
    }

    @Test func changingCase() {
        let s = session("don't STOP straße", 0..<17)
        s.perform(.changeCase(.titleCase))
        #expect(s.document.text == "Don't Stop Straße")
        s.perform(.changeCase(.uppercase))
        #expect(s.document.text == "DON'T STOP STRASSE")
        #expect(s.selection == 0..<18)
    }
}

@MainActor
@Suite struct SelectingTests {
    @Test func selectsLastSentenceThenDeletesIt() {
        let s = session("First one. Second one. Third one.")
        s.perform(.selectUnit(.sentence, .previous()))
        #expect(s.selectedText == "Third one.")
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "First one. Second one. ")
    }

    @Test func selectsWords() {
        let s = session("one two three", 5..<5)
        s.perform(.selectUnit(.word, .current))
        #expect(s.selectedText == "two")
        s.perform(.selectUnit(.word, .next()))
        #expect(s.selectedText == "three")
        s.perform(.selectUnit(.word, .previous()))
        #expect(s.selectedText == "two")
    }

    @Test func selectsSeveralUnits() {
        // The cursor is inside "four".
        let s = session("One two. Three four five.\n\nSix seven.", 16..<16)
        func selected(_ unit: TextUnit, _ choice: UnitChoice) -> String? {
            s.perform(.select(16..<16))
            return s.perform(.selectUnit(unit, choice)) ? s.selectedText : nil
        }
        #expect(selected(.word, .previous()) == "Three")
        #expect(selected(.word, .previous(3)) == "One two. Three")
        #expect(selected(.word, .next(2)) == "five.\n\nSix")
        #expect(selected(.word, .last(of: .sentence)) == "five")
        #expect(selected(.word, .last(2, of: .sentence)) == "four five")
        #expect(selected(.word, .first(of: .paragraph)) == "One")
        #expect(selected(.word, .last(of: .document)) == "seven")
        #expect(selected(.sentence, .last(of: .paragraph)) == "Three four five.")
        #expect(selected(.sentence, .previous()) == "One two.")
        #expect(selected(.paragraph, .next()) == "Six seven.")
        #expect(selected(.word, .number(3, of: .paragraph)) == "Three")
        #expect(selected(.word, .number(3, of: .document, fromEnd: true)) == "five")
        #expect(selected(.word, .number(4, of: .sentence)) == nil && selected(.word, .number(0, of: .sentence)) == nil)
        // Asking for too many selects all there are, and asking for none that exist does nothing.
        #expect(selected(.word, .last(9, of: .sentence)) == "Three four five")
        #expect(selected(.paragraph, .previous()) == nil)
        #expect(s.selection == 16..<16)
    }

    @Test func theLetterBeforeTheSelectionDoesNotCount() {
        let s = session("日本語。英語。", 1..<2)
        s.perform(.selectUnit(.character, .current))
        #expect(s.selectedText == "本")
        s.perform(.select(4..<7))
        s.perform(.selectUnit(.sentence, .current))
        #expect(s.selectedText == "英語。")
    }

    @Test func movesToEdgesAndStaysThere() {
        let s = session("One two. Three four.", 12..<12)
        for _ in 1...2 {
            s.perform(.moveToEdge(.backward, .sentence, extending: false))
            #expect(s.selection == 9..<9)
        }
        for _ in 1...2 {
            s.perform(.moveToEdge(.forward, .sentence, extending: true))
            #expect(s.selectedText == "Three four.")
        }
        s.perform(.moveToEdge(.backward, .paragraph, extending: false))
        #expect(s.selection == 0..<0)
    }

    @Test func movesBetweenHeadings() {
        func heading(_ text: String) -> Block { .paragraph(Paragraph(text, format: ParagraphFormat(style: .heading1))) }
        let s = EditorSession(document: RichDocument([heading("A"), .paragraph(Paragraph("text")), heading("B")]))
        #expect(!s.canPerform(.moveToHeading(.backward)))
        s.perform(.moveToHeading(.forward))
        #expect(s.selection == 7..<7)
        #expect(!s.canPerform(.moveToHeading(.forward)))
        s.perform(.moveToHeading(.backward))
        #expect(s.selection == 0..<0)
    }

    @Test func movesAndExtendsByWord() {
        let s = session("one two\nthree", 7..<7)
        s.perform(.move(.forward, .word, extending: false))
        #expect(s.selection == 13..<13)
        s.perform(.move(.backward, .word, extending: true))
        #expect(s.selectedText == "three")
    }

    @Test func movingStopsAtTheEnds() {
        let s = session("ab")
        s.perform(.move(.forward, .word, extending: false))
        #expect(s.selection == 2..<2)
        s.perform(.move(.backward, .document, extending: false))
        #expect(!s.canPerform(.delete(.backward, .word)))
    }
}

@MainActor
@Suite struct FormattingTests {
    @Test func togglesBoldOnAndOff() {
        let s = session("one two", 0..<3)
        s.perform(.toggle(.bold))
        #expect(s.isOn(.bold))
        #expect(s.document.paragraphs[0].paragraph.runs.count == 2)
        s.perform(.select(0..<7))
        #expect(!s.isOn(.bold))
        s.perform(.toggle(.bold))
        #expect(s.isOn(.bold))
        s.perform(.toggle(.bold))
        #expect(!s.isOn(.bold))
    }

    @Test func headingsStartBoldAndCanBeUnbolded() {
        let s = session("Title", 0..<5)
        s.perform(.formatParagraphs(.style(.heading1)))
        #expect(s.isOn(.bold))
        s.perform(.toggle(.bold))
        #expect(!s.isOn(.bold))
    }

    @Test func formatWithNoSelectionAppliesToNextTyping() {
        let s = session("a")
        s.perform(.toggle(.italic))
        s.perform(.insertText("b"))
        s.perform(.insertText("c"))
        let runs = s.document.paragraphs[0].paragraph.runs
        #expect(runs.map(\.text) == ["a", "bc"])
        #expect(runs[1].format.italic == true)
    }

    @Test func typingAfterLinkIsNotLinked() {
        let s = session("site", 0..<4)
        s.perform(.formatText(.link("https://example.com")))
        s.perform(.collapseSelection(.forward))
        s.perform(.insertText("!"))
        #expect(s.document.paragraphs[0].paragraph.runs.last == Run("!"))
        s.perform(.select(2..<2))
        s.perform(.insertText("x"))
        #expect(s.document.paragraphs[0].paragraph.runs[0].text == "sixte")
    }

    @Test func clearKeepsLinks() {
        let s = session("site", 0..<4)
        s.perform(.formatText(.link("https://example.com")))
        s.perform(.toggle(.bold))
        s.perform(.formatText(.clear))
        #expect(s.directFormat.bold == nil)
        #expect(s.directFormat.link == "https://example.com")
    }

    @Test func copiesStyleToOtherText() {
        let s = session("one two\nthree", 0..<3)
        s.perform(.toggle(.bold))
        s.perform(.copyStyles)
        s.perform(.select(8..<13))
        s.perform(.pasteStyles)
        #expect(s.isOn(.bold))
        #expect(s.document.text == "one two\nthree")
    }

    @Test func reportsWhichCommandsAreActive() {
        let s = session("one", 0..<3)
        let red = EditorCommand.formatText(.color(NamedColor.text[0].color))
        #expect(!s.isActive(red))
        #expect(s.isActive(.formatText(.color(nil))))
        #expect(s.isActive(.formatParagraphs(.style(.normal))))
        s.perform(red)
        #expect(s.isActive(red))
        #expect(!s.isActive(.formatText(.clear)))
    }

    @Test func listsContinueAndEnd() {
        let s = session("one")
        s.perform(.toggleList(.checklist))
        s.perform(.toggleChecked)
        s.perform(.insertParagraph)
        #expect(s.document.paragraphs.map(\.paragraph.format.list?.isChecked) == [true, false])
        s.perform(.insertParagraph)
        #expect(s.document.paragraphs.count == 2)
        #expect(s.document.paragraphs[1].paragraph.format.list == nil)
    }
}

@MainActor
@Suite struct FindingAndLinkingTests {
    @Test func findsForwardAndBackwardAndWraps() {
        let s = session("Cat cat dog CAT", 0..<0)
        let cat = FindQuery("cat")
        s.perform(.find(cat, .forward))
        #expect(s.selection == 0..<3)
        s.perform(.find(cat, .forward))
        #expect(s.selection == 4..<7)
        s.perform(.find(cat, .backward))
        s.perform(.find(cat, .backward))
        #expect(s.selection == 12..<15)
        s.perform(.find(FindQuery("cat", matchesCase: true), .forward))
        #expect(s.selection == 4..<7)
        #expect(!s.canPerform(.find(FindQuery("bird"), .forward)))
        #expect(!s.canPerform(.find(FindQuery(""), .forward)))
    }

    /// Recognizers write straight ones, and typing makes them curly.
    @Test func theShapeOfQuotationMarksMakesNoDifference() {
        let document = RichDocument(text: "I don’t know “why” she can't")
        #expect(document.matches(for: FindQuery("don't")) == [2..<7])
        #expect(document.matches(for: FindQuery("CAN’T")) == [23..<28])
        #expect(document.matches(for: FindQuery("\"why\"")) == [13..<18])
        #expect(document.matches(for: FindQuery("don't", matchesCase: true)).isEmpty)
    }

    @Test func replacesAllInOneStepAndKeepsFormatting() {
        let s = session("a cat, a cat", 2..<5)
        s.perform(.toggle(.bold))
        s.perform(.replaceAll(FindQuery("cat"), with: "horse"))
        #expect(s.document.text == "a horse, a horse")
        #expect(s.document.paragraphs[0].paragraph.runs[1].text == "horse")
        #expect(s.document.paragraphs[0].paragraph.runs[1].format.bold == true)
        s.perform(.undo)
        #expect(s.document.text == "a cat, a cat")
    }

    @Test func replacesAllAcrossLinesAndTables() {
        let table = Block.table(Table(cells: [[Cell([Paragraph("cat")]), Cell([Paragraph("a cat"), Paragraph("cat cat")])]]))
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let s = EditorSession(document: RichDocument([.paragraph(Paragraph("cat and cat")), table, .paragraph(Paragraph("the cat"))]), undoManager: undoManager)
        let original = s.document, end = original.length
        s.perform(.select(end..<end))
        s.perform(.replaceAll(FindQuery("cat"), with: "big\ndog"))
        #expect(s.document.text == original.text.replacing("cat", with: "big\ndog"))
        #expect(s.document.blocks.count == 6)
        #expect(s.selection == Range(at: s.document.length))
        s.perform(.undo)
        #expect(s.document == original)
        s.perform(.replaceAll(FindQuery("cat"), with: ""))
        #expect(s.document.text == original.text.replacing("cat", with: ""))
    }

    @Test func replacingAllKeepsTheCursorInPlace() {
        let s = session("a cat, a cat end", 13..<13)
        s.perform(.replaceAll(FindQuery("cat"), with: "horse"))
        #expect(s.document.text == "a horse, a horse end")
        #expect(s.selection == 17..<17)
    }

    @Test func replacesManyPlacesInOneStep() {
        let s = session("one two\nthree one", 4..<7)
        s.perform(.replaceText([TextReplacement(0..<3, with: "first"), TextReplacement(4..<7, with: "second"), TextReplacement(14..<17, with: "")]))
        #expect(s.document.text == "first second\nthree ")
        #expect(s.selectedText == "second")
        s.perform(.undo)
        #expect(s.document.text == "one two\nthree one")
        // A place that covers a line break, and one beyond the end.
        s.perform(.select(8..<13))
        s.perform(.replaceText([TextReplacement(4..<8, with: "+"), TextReplacement(14..<99, with: "1\n2")]))
        #expect(s.document.text == "one +three 1\n2")
        #expect(s.selectedText == "three")
    }

    @Test func editsAndRemovesTheLinkAroundTheCursor() {
        let s = session("see site now", 4..<8)
        s.perform(.setLink("example.com"))
        s.perform(.select(5..<7))
        s.perform(.toggle(.bold))
        s.perform(.select(6..<6))
        #expect(s.selectedLink == "https://example.com")
        s.perform(.setLink("me@example.com"))
        s.perform(.select(4..<8))
        #expect(s.isActive(.formatText(.link("mailto:me@example.com"))))
        s.perform(.select(6..<6))
        s.perform(.setLink(nil))
        #expect(s.selectedLink == nil)
        #expect(!s.canPerform(.setLink(nil)))
    }

    @Test func writesLinks() {
        // At the cursor, with and without a text of its own.
        let s = session("see  now", 4..<4)
        #expect(s.perform(.writeLink("site", to: .address("example.com"))))
        #expect(s.document.text == "see site now" && s.document.linkRange(at: 5) == 4..<8 && s.selection == 8..<8)
        s.perform(.undo)
        s.perform(.writeLink(nil, to: .address("me@example.com")))
        #expect(s.document.text == "see me@example.com now")
        s.perform(.undo)
        #expect(s.document.text == "see  now")
        #expect(!s.canPerform(.writeLink("site", to: .address("not an address"))) && !s.canPerform(.writeLink("x", to: nil)))

        // Selected text keeps its looks if it stays the same.
        let t = session("one two three", 0..<3)
        t.perform(.toggle(.bold))
        t.perform(.select(0..<7))
        t.perform(.writeLink(nil, to: .address("example.com")))
        #expect(t.document.linkRange(at: 5) == 0..<7 && t.document.textFormat(at: 1).bold == true && t.document.textFormat(at: 5).bold != true)

        // A link that changes its text and its address is one step.
        t.perform(.select(2..<2))
        #expect(t.linkAroundSelection == 0..<7)
        t.perform(.select(0..<7))
        t.perform(.writeLink("first", to: .address("example.org")))
        #expect(t.document.text == "first three" && t.document.textFormat(at: 1).link == "https://example.org")
        t.perform(.undo)
        #expect(t.document.text == "one two three" && t.document.linkRange(at: 5) == 0..<7)
        t.perform(.select(0..<7))
        t.perform(.writeLink(nil, to: nil))
        #expect(t.document.text == "one two three" && t.document.linkRange(at: 5) == nil)
    }

    @Test func findsTheLinkAroundASelection() {
        let s = session("see site now", 4..<8)
        s.perform(.setLink("example.com"))
        for (selection, link) in [(5..<6, 4..<8), (4..<8, 4..<8), (4..<4, 4..<8), (8..<8, 4..<8)] {
            s.perform(.select(selection))
            #expect(s.linkAroundSelection == link && s.selectedLink != nil, "\(selection)")
        }
        // Text beside it is not part of it.
        for selection in [8..<12, 0..<4, 0..<8, 1..<1] {
            s.perform(.select(selection))
            #expect(s.linkAroundSelection == nil && s.selectedLink == nil, "\(selection)")
        }
        s.perform(.select(6..<12))
        #expect(s.linkAroundSelection == nil && s.selectedLink == "https://example.com")
    }

    @Test func headingLinksSurviveRenaming() {
        let s = session("Plan\ntext", 0..<4)
        s.perform(.formatParagraphs(.style(.heading1)))
        s.perform(.select(9..<9))
        s.perform(.writeLink(nil, to: .heading(at: 0)))
        #expect(s.document.text == "Plan\ntextPlan")
        s.perform(.replaceText([TextReplacement(0..<4, with: "New name")]))
        s.perform(.select(s.document.length..<s.document.length))
        #expect(s.document.position(ofLink: s.selectedLink ?? "") == 0)
    }

    @Test func unsafeOrBrokenAddressesAreRefused() {
        for bad in ["", "two words", "javascript:alert(1)", "file:///etc/passwd", "word"] {
            #expect(LinkAddress.completed(bad) == nil, "\(bad)")
        }
        #expect(LinkAddress.completed(" example.com/a ") == "https://example.com/a")
        #expect(LinkAddress.completed("http://example.com") == "http://example.com")
    }

    /// Swift takes "é" as one letter for the same text as "e" with an accent, but positions differ.
    @Test(arguments: [
        ("youtube.com/@name", "https://youtube.com/@name"), ("me@example.com", "mailto:me@example.com"),
        ("example.com/?to=me@example.com", "https://example.com/?to=me@example.com"),
    ])
    func addressesAreCompletedAsWebsitesOrEmail(_ text: String, _ address: String) {
        #expect(LinkAddress.completed(text) == address)
    }

    @Test func textIsOnlyTheSameIfItsPositionsAre() {
        #expect(RichDocument(text: "caf\u{E9}") != RichDocument(text: "cafe\u{301}"))
        let s = session("caf\u{E9} now", 0..<4)
        s.perform(.insertText("cafe\u{301}"))
        #expect(s.document.length == 9)
        #expect(s.document.paragraph(at: 9).end == 9)
    }

    @Test func countsWords() {
        let count = TextStatistics("It's a  test.\n\n Really 👨‍👩‍👧\n")
        #expect(count.words == 4)
        #expect(count.characters == 22)
        #expect(count.charactersWithoutSpaces == 17)
        #expect(count.paragraphs == 2)
        #expect(TextStatistics("").words == 0)
    }

    @Test func onlyDocumentsWithNothingInThemAreEmpty() {
        #expect(RichDocument().isEmpty)
        #expect(!RichDocument(text: " ").isEmpty)
        #expect(!RichDocument(text: "\n").isEmpty)
        let s = session("", 0..<0)
        s.perform(.insertTable(rows: 1, columns: 1))
        #expect(!s.document.isEmpty)
    }

    @Test func outlineListsHeadings() {
        let s = session("Title\nbody\nPart", 0..<0)
        s.perform(.formatParagraphs(.style(.title)))
        s.perform(.select(11..<11))
        s.perform(.formatParagraphs(.style(.heading2)))
        #expect(s.document.outline == [
            OutlineItem(level: 1, title: "Title", position: 0), OutlineItem(level: 2, title: "Part", position: 11),
        ])
    }
}

@MainActor
@Suite struct TableTests {
    private func withTable() -> EditorSession {
        let s = session("before\nafter", 6..<6)
        s.perform(.insertTable(rows: 2, columns: 2))
        for text in ["a", "b", "c", "d"] {
            s.perform(.insertText(text))
            if text != "d" { s.perform(.moveToCell(.forward)) }
        }
        return s
    }

    @Test func fillsCellsInOrder() {
        let s = withTable()
        #expect(s.document.text == "before\na\nb\nc\nd\n\nafter")
        #expect(s.document.table(at: 1)?.rows.count == 2)
    }

    @Test func movingPastTheLastCellAddsARow() {
        let s = withTable()
        s.perform(.moveToCell(.forward))
        #expect(s.document.table(at: 1)?.rows.count == 3)
        #expect(s.selectedCells?.rows == 2...2)
        #expect(s.selectedCells?.columns == 0...0)
    }

    @Test func addsAndRemovesRowsAndColumns() {
        let s = withTable()
        s.perform(.insertTableColumn(.before))
        #expect(s.document.table(at: 1)?.columnCount == 3)
        #expect(abs(s.document.table(at: 1)!.columnWidths.reduce(0, +) - 1) < 0.0001)
        s.perform(.deleteTableColumns)
        s.perform(.deleteTableRows)
        #expect(s.document.table(at: 1)?.rows.count == 1)
        s.perform(.deleteTableRows)
        #expect(s.document.table(at: 1) == nil)
    }

    @Test func partialSelectionEmptiesCellsButKeepsTheTable() {
        let s = withTable()
        // From inside "before" to inside the second cell.
        s.perform(.select(3..<10))
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "bef\n\n\nc\nd\n\nafter")
        #expect(s.document.table(at: 1)?.rows.count == 2)
    }

    @Test func fullSelectionRemovesTheTable() {
        let s = withTable()
        s.perform(.select(3..<(s.document.length - 2)))
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "befer")
    }

    @Test func returnLeavesAListAlsoAtTheStartOfTheFirstTable() {
        let s = session("")
        s.perform(.insertTable(rows: 1, columns: 1))
        s.perform(.toggleList(.bulleted))
        let blocks = s.document.blocks.count
        s.perform(.insertParagraph)
        #expect(s.document.blocks.count == blocks)
        #expect(s.document.paragraphs[0].paragraph.format.list == nil)
    }

    @Test func aTableThatStartsTheDocumentIsLikeAnyOther() {
        let s = session("")
        s.perform(.insertTable(rows: 2, columns: 2))
        s.perform(.insertText("a"))
        let table = s.document
        s.perform(.selectAll)
        #expect(s.document.content(in: s.selection).table(at: 0) == table.table(at: 0))
        s.perform(.delete(.backward, .character))
        #expect(s.document == RichDocument())
        s.perform(.undo)
        #expect(s.document == table)

        // Nothing but the table: only its text goes away.
        let end = s.document.paragraphs(ofBlock: 0).last!.end
        s.perform(.select(0..<end))
        s.perform(.delete(.backward, .character))
        #expect(s.document.table(at: 0)?.rows.count == 2 && s.document.text.allSatisfy { $0 == "\n" })
    }

    @Test func whatFollowsADeletedTableKeepsItsLook() {
        let s = session("")
        s.perform(.insertTable(rows: 1, columns: 1))
        s.perform(.select(s.document.length..<s.document.length))
        s.perform(.insertText("Title"))
        s.perform(.formatParagraphs(.style(.heading1)))
        s.perform(.select(0..<3))
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "tle" && s.document.paragraphs[0].paragraph.format.style == .heading1)
    }

    @Test func returnMakesRoomAboveATableThatStartsTheDocument() {
        let s = session("")
        s.perform(.insertTable(rows: 1, columns: 2))
        s.perform(.select(0..<0))
        s.perform(.insertParagraph)
        #expect(s.document.paragraphs.map(\.location.block) == [0, 1, 1, 2])
        #expect(s.selection == 0..<0 && s.selectedCells == nil)
        s.perform(.undo)
        // In a cell with text before the cursor, and in any other table, it stays a new line in the cell.
        s.perform(.insertText("ab"))
        s.perform(.select(1..<1))
        s.perform(.insertParagraph)
        #expect(s.document.table(at: 0)?.rows[0][0].paragraphs.map(\.text) == ["a", "b"])
    }

    @Test func backspaceBelowATableOnlyMovesTheCursor() {
        let s = session("")
        s.perform(.insertTable(rows: 1, columns: 1))
        s.perform(.select(1..<1))
        s.perform(.insertText("below"))
        s.perform(.select(1..<1))
        let before = s.document
        s.perform(.delete(.backward, .character))
        #expect(s.document == before && s.selection == 0..<0)
    }

    @Test func deletingAtTheEdgeOfACellDoesNothing() {
        let s = withTable()
        s.perform(.select(9..<9))
        s.perform(.delete(.backward, .character))
        #expect(s.document.text == "before\na\nb\nc\nd\n\nafter")
    }

    @Test func deletingStopsAtTheEdgeOfATable() {
        let s = EditorSession(document: RichDocument([
            .paragraph(Paragraph("one two")), .table(Table(rows: 1, columns: 1)), .paragraph(Paragraph("three")),
        ]), undoManager: UndoManager())
        let document = s.document
        // The nearest word is on the other side of the empty table.
        s.perform(.select(9..<9))
        #expect(s.perform(.delete(.backward, .word)))
        #expect(s.document == document)
        #expect(s.selection == 8..<8)
        s.perform(.select(7..<7))
        #expect(!s.canPerform(.delete(.forward, .word)))
        #expect(!s.perform(.delete(.forward, .word)))
        #expect(s.document == document)
        s.perform(.select(14..<14))
        s.perform(.delete(.backward, .paragraph))
        #expect(s.document.text == "one two\n\n")
    }

    @Test func replacingInSeveralPlacesCanRemoveATable() {
        let s = EditorSession(document: RichDocument([.table(Table(cells: [[Cell([Paragraph("a")]), Cell([Paragraph("b")])]])), .paragraph(Paragraph("end"))]), undoManager: UndoManager())
        s.perform(.replaceText([TextReplacement(0..<0, with: "x"), TextReplacement(0..<4, with: "")]))
        #expect(s.document == RichDocument(text: "xend"))
    }

    @Test func tableCommandsNeedATable() {
        let s = session("text")
        #expect(!s.canPerform(.insertTableRow(.after)))
        #expect(!s.perform(.deleteTable))
        #expect(!withTable().canPerform(.insertTable(rows: 1, columns: 1)))
    }

    @Test func randomEditsKeepTheDocumentValid() {
        var generator = SeededGenerator(state: 7)
        for _ in 0..<60 {
            let s = withTable()
            let original = s.document
            var steps = 0
            for _ in 0..<25 {
                let a = Int.random(in: 0...s.document.length, using: &generator)
                let b = Int.random(in: 0...s.document.length, using: &generator)
                s.perform(.select(min(a, b)..<max(a, b)))
                let commands: [EditorCommand] = [
                    .insertText("x\ny"), .delete(.forward, .word), .insertParagraph, .insertTable(rows: 1, columns: 2),
                    .insertTableRow(.before), .deleteTableColumns, .toggle(.bold), .toggleList(.numbered),
                    .insertContent(s.document.content(in: s.selection)),
                ]
                let before = s.document
                s.perform(commands.randomElement(using: &generator)!)
                if s.document != before { steps += 1 }
                #expect(s.document.text.utf16.count == s.document.length)
                #expect(s.selection.upperBound <= s.document.length)
                if case .table = s.document.blocks.last { Issue.record("The document ends with a table") }
            }
            for _ in 0..<steps { s.perform(.undo) }
            #expect(s.document == original)
        }
    }

    /// Undo steps only keep what differs, so each has to fit the document that is there when its turn comes.
    @Test func undoAndRedoGoThroughEveryVersion() {
        var generator = SeededGenerator(state: 11)
        for _ in 0..<40 {
            let s = withTable()
            var versions = [s.document], current = 0
            for _ in 0..<60 {
                switch Int.random(in: 0..<10, using: &generator) {
                case 0..<3 where current > 0:
                    s.perform(.undo)
                    current -= 1
                case 3 where current < versions.count - 1:
                    s.perform(.redo)
                    current += 1
                default:
                    let a = Int.random(in: 0...s.document.length, using: &generator), b = Int.random(in: 0...s.document.length, using: &generator)
                    // Otherwise, typing at the same place would join the step before.
                    s.endTyping()
                    s.perform(.select(min(a, b)..<max(a, b)))
                    if Bool.random(using: &generator) {
                        // Typing goes on in the same step.
                        for letter in ["a", "b", "\n", "c"] { s.perform(.insertText(letter)) }
                        s.endTyping()
                        guard s.document != versions[current] else { continue }
                        // A line break is its own step, so only the last version is known.
                        for _ in 0..<4 where s.document != versions[current] { s.perform(.undo) }
                        #expect(s.document == versions[current])
                        versions = Array(versions[...current])
                        continue
                    }
                    s.performAsOneStep {
                        s.perform([.insertText("x\ny"), .toggle(.bold), .selectAll, .insertTable(rows: 1, columns: 1)].randomElement(using: &generator)!)
                        s.perform([.insertText("z"), .toggleList(.bulleted), .delete(.backward, .word), .formatText(.fontSize(20))].randomElement(using: &generator)!)
                    }
                    guard s.document != versions[current] else { continue }
                    versions = versions[...current] + [s.document]
                    current += 1
                }
                #expect(s.document == versions[current])
            }
            while current > 0 {
                s.perform(.undo)
                current -= 1
                #expect(s.document == versions[current])
            }
        }
    }

    @Test func positionsFitAfterEveryChange() {
        let s = withTable()
        func check() {
            for position in 0...s.document.length {
                #expect(s.document.paragraph(at: position).location == s.document.paragraphs.first { $0.end >= position }?.location)
            }
        }
        check()
        for command: EditorCommand in [.insertText("one\ntwo"), .insertTableRow(.after), .selectAll, .toggle(.bold), .undo, .undo, .insertParagraph] {
            s.perform(command)
            check()
        }
        for block in s.document.blocks.indices {
            #expect(s.document.paragraphs(ofBlock: block).map(\.location) == s.document.paragraphs.map(\.location).filter { $0.block == block })
        }
    }
}

@MainActor
@Suite struct WatchingTests {
    @Test func aMomentLastsUntilSomethingHappens() {
        let s = session("one two", 0..<3)
        let moment = s.moment
        _ = (s.isOn(.bold), s.canPerform(.copyStyles), s.directFormat)
        s.perform(.select(0..<3))
        #expect(s.moment == moment, "The same selection again is nothing new")
        s.perform(.toggle(.bold))
        #expect(s.moment != moment)
        let bold = s.moment
        s.perform(.select(4..<4))
        #expect(s.moment != bold)
        let cursor = s.moment
        s.perform(.toggle(.italic))
        #expect(s.moment != cursor, "The next typed text looks different")
    }

    @Test func copyingALookReachesOtherWindows() {
        let s = session("one", 0..<3), other = session("two", 0..<3)
        let moment = other.moment
        s.perform(.copyStyles)
        #expect(other.moment != moment, "Now it can be applied there")
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 31)
    }
}

/// Text copied from part of a heading looks the same wherever it is pasted.
@MainActor @Test func pastingKeepsTheLookOfTheStyle() {
    let heading = Paragraph("Big news", format: ParagraphFormat(style: .heading1))
    let copied = RichDocument([.paragraph(heading)]).content(in: 0..<3)

    let empty = EditorSession(document: RichDocument([.paragraph(Paragraph()), .paragraph(Paragraph("x"))]))
    empty.perform(.insertContent(copied))
    #expect(empty.document.paragraphs[0].paragraph == Paragraph("Big", format: ParagraphFormat(style: .heading1)))

    let body = EditorSession(document: RichDocument(text: "one two"))
    body.perform(.select(4..<4))
    body.perform(.insertContent(copied))
    let runs = body.document.paragraphs[0].paragraph.runs
    #expect(body.document.paragraphs[0].paragraph.format.style == .normal)
    #expect(runs.map(\.text) == ["one ", "Big", "two"])
    #expect(runs[1].format.bold == true && runs[1].format.fontSize == 24)

    let list = ParagraphFormat(list: ListItem(.bulleted))
    let item = EditorSession(document: RichDocument([.paragraph(Paragraph("", format: list))]))
    item.perform(.insertContent(copied))
    #expect(item.document.paragraphs[0].paragraph.format == list)
    #expect(item.document.paragraphs[0].paragraph.runs[0].format.bold == true)

    let moved = EditorSession(document: RichDocument([.paragraph(heading), .paragraph(Paragraph("end"))]))
    moved.perform(.select(0..<3))
    moved.perform(.moveSelection(to: 12))
    #expect(moved.document.text == " news\nendBig")
    #expect(moved.document.paragraphs[1].paragraph.runs.last?.format.bold == true)
}

/// Bugs found while reviewing the code.
@MainActor
@Suite struct EdgeCaseTests {
    private func session(_ blocks: [Block], _ selection: Range<Int>) -> EditorSession {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let session = EditorSession(document: RichDocument(blocks), undoManager: undoManager)
        session.perform(.select(selection))
        return session
    }

    private func table(_ text: String) -> Block { .table(Table(cells: [[Cell([Paragraph(text)])]])) }

    @Test func deletingAtTheStartOfTheDocumentEndsTheList() {
        let s = session([.paragraph(Paragraph("a", format: ParagraphFormat(list: ListItem(.bulleted))))], 0..<0)
        #expect(s.perform(.delete(.backward, .character)))
        #expect(s.document.paragraphs[0].paragraph.format.list == nil)
        #expect(!s.canPerform(.delete(.backward, .character)))
    }

    @Test func cursorFollowsInsertedTables() {
        let s = session([.paragraph(Paragraph("abc"))], 3..<3)
        s.perform(.insertContent(RichDocument([table("x"), .paragraph(Paragraph("end"))])))
        #expect(s.selection == s.document.length..<s.document.length)
    }

    @Test func deletingClearsEveryTableInTheSelection() {
        let s = session([table("a1"), table("b2"), table("c3"), .paragraph(Paragraph("end"))], 0..<8)
        s.perform(.delete(.backward, .character))
        #expect(s.document.text.filter { !$0.isNewline } == "end")
    }

    @Test func linksFollowTheTextOfAHeading() {
        var format = ParagraphFormat(style: .heading1)
        format.anchor = "x"
        let s = session([.paragraph(Paragraph("Head", format: format))], 0..<0)
        s.perform(.insertParagraph)
        #expect(s.document.paragraphs.map(\.paragraph.format.anchor) == [nil, "x"])
    }

    @Test func copiedHeadingsDoNotTakeOverLinks() {
        var format = ParagraphFormat(style: .heading1)
        format.anchor = "x"
        let heading = Block.paragraph(Paragraph("Head", format: format))
        let s = session([heading, .paragraph(Paragraph("text"))], 5..<9)
        s.perform(.insertContent(RichDocument([heading])))
        #expect(s.document.paragraphs.compactMap(\.paragraph.format.anchor) == ["x"])
        // Replacing the heading with a copy of itself keeps them.
        s.perform(.selectAll)
        s.perform(.insertContent(RichDocument([heading])))
        #expect(s.document.paragraphs.compactMap(\.paragraph.format.anchor) == ["x"])
    }

    @Test func movingEndsASelectionLikeTheArrowKeys() {
        let s = session([.paragraph(Paragraph("one two"))], 2..<5)
        s.perform(.move(.backward, .character, extending: false))
        #expect(s.selection == 2..<2)
        #expect(s.perform(.move(.backward, .character, extending: false)))
        #expect(s.selection == 1..<1)
        s.perform(.select(0..<0))
        #expect(!s.perform(.move(.backward, .character, extending: false)))
    }

    @Test func replacingBlocksKeepsTheCursorBesideItsText() {
        let blocks = ["one", "two 👍", "three"].map { Block.paragraph(Paragraph($0)) }
        // Text before, inside, and after the change.
        for (selection, expected) in [(1..<2, 1..<2), (5..<6, 5..<6), (6..<10, 6..<11), (12..<14, 13..<15)] {
            let s = session(blocks, selection)
            s.perform(.replaceBlocks([BlockReplacement(1..<2, with: [.paragraph(Paragraph("two 👎x"))])]))
            #expect(s.document.text == "one\ntwo 👎x\nthree")
            #expect(s.selection == expected)
            s.perform(.undo)
            #expect(s.selection == selection)
        }
        let s = session(blocks, 0..<0)
        s.perform(.replaceBlocks([BlockReplacement(0..<99, with: [.table(Table(rows: 1, columns: 1))])]))
        #expect(s.document.blocks.count == 2, "Text can always follow a table")
    }

    @Test func oneStepIsOneUndo() {
        let s = session([.paragraph(Paragraph("one"))], 3..<3)
        s.performAsOneStep(named: "Nothing") {}
        #expect(!s.canPerform(.undo))
        s.performAsOneStep(named: "Both") {
            s.perform(.insertText("x"))
            s.perform(.selectAll)
            s.perform(.formatText(.bold(true)))
        }
        #expect(s.undoManager.undoActionName == "Both")
        s.perform(.undo)
        #expect(s.document == RichDocument(text: "one"))
        #expect(s.selection == 3..<3)
        #expect(!s.canPerform(.undo))
        s.perform(.redo)
        #expect(s.document.text == "onex")
    }

    @Test func manyReplacementsKeepTheCursorBetweenThem() {
        let s = EditorSession(document: RichDocument(text: "one\ntwo\nthree\nfour"), undoManager: UndoManager())
        s.perform(.select(9..<12))
        // Four grows, a paragraph comes before "three", and "one" goes away.
        s.perform(.replaceBlocks([
            BlockReplacement(3..<4, with: [.paragraph(Paragraph("fourteen"))]), BlockReplacement(2..<2, with: [.paragraph(Paragraph("new"))]),
            BlockReplacement(0..<1, with: []),
        ]))
        #expect(s.document.text == "two\nnew\nthree\nfourteen")
        #expect((s.document.text as NSString).substring(with: NSRange(s.selection)) == "hre")
    }
}
