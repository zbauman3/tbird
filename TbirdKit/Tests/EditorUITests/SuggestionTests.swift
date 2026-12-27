import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// macOS shows inline suggestions as unfinished text. These tests replay the calls it makes to a
/// text view, as recorded from a plain `NSTextView` on macOS 27.3.
@MainActor
private final class Typist {
    let session: EditorSession
    let controller: EditorViewController
    let view: EditorTextView
    private var start = 0

    init(_ text: String) throws {
        session = EditorSession(document: RichDocument(text: text))
        controller = EditorViewController(session: session)
        view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
        view.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
    }

    /// Shows `word` with everything after `typed` as a suggestion. The first call replaces the
    /// letters that are already in the document, and later ones replace the last suggestion.
    func show(_ word: String, typed: Int, from start: Int) {
        self.start = start
        let text = NSMutableAttributedString(string: word)
        if typed < word.utf16.count {
            text.addAttributes([.init("NSTextCompletion"): 1, .foregroundColor: NSColor.gray], range: NSRange(typed..<word.utf16.count))
        }
        var replaced = view.markedRange()
        if replaced.length == 0 {
            let cursor = view.selectedRange().location
            view.setMarkedText("", selectedRange: NSRange(), replacementRange: NSRange(location: cursor, length: 0))
            replaced = NSRange(start..<cursor)
        }
        view.setMarkedText(text, selectedRange: NSRange(location: typed, length: 0), replacementRange: replaced)
    }

    /// Ends the suggestion with the text that should stay.
    func end(with text: String) {
        show(text, typed: text.utf16.count, from: start)
        view.unmarkText()
    }

    var text: String { session.document.text }
}

@MainActor
@Test func ignoredSuggestionsAreNotTyped() throws {
    let typist = try Typist("This is unf")
    for typed in 3...10 { typist.show("unfortunate", typed: typed, from: 8) }
    // The next letter does not match, so the suggestion goes away.
    typist.end(with: "unfortunatl")
    #expect(typist.text == "This is unfortunatl")
    #expect(typist.view.string == typist.text)
    #expect(!typist.view.hasMarkedText())
    #expect(typist.view.selectedRange() == NSRange(location: 19, length: 0))
    typist.view.insertText("y", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(typist.text == "This is unfortunatly")
}

@MainActor
@Test func acceptedSuggestionsAreTypedOnce() throws {
    let typist = try Typist("Thank you very m")
    typist.show("much", typed: 1, from: 15)
    typist.show("much", typed: 2, from: 15)
    typist.end(with: "much ")
    #expect(typist.text == "Thank you very much ")
    #expect(typist.view.string == typist.text)
    #expect(typist.view.selectedRange() == NSRange(location: 20, length: 0))
}

@MainActor
@Test func deletingDuringASuggestionDeletesOneLetter() throws {
    let typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.end(with: "mu")
    typist.view.deleteBackward(nil)
    #expect(typist.text == "Thank you very m")
    #expect(typist.view.string == typist.text)
}

@MainActor
@Test func unfinishedSuggestionsKeepOnlyTypedLetters() throws {
    // The system can end a suggestion while its text is still showing, as when focus moves.
    var typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.view.unmarkText()
    #expect(typist.text == "Thank you very mu")

    // A command, from a menu or from voice, works on what was typed.
    typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.session.perform(.selectAll)
    #expect(typist.text == "Thank you very mu")
    #expect(typist.session.selection == 0..<17)
    #expect(typist.view.string == typist.text)

    // Moving the cursor.
    typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.view.setSelectedRange(NSRange(location: 2, length: 0))
    typist.session.perform(.insertText("X"))
    #expect(typist.text == "ThXank you very mu")
}

@MainActor
@Test func savingIncludesLettersTypedDuringASuggestion() throws {
    let typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.session.endTyping()
    #expect(typist.text == "Thank you very mu")
    #expect(typist.view.string == typist.text)
}

@MainActor
@Test func savingDoesNotInterruptOtherUnfinishedText() throws {
    let typist = try Typist("caf")
    let noRange = NSRange(location: NSNotFound, length: 0)
    typist.view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: noRange)
    typist.session.endTyping()
    #expect(typist.view.hasMarkedText())
    typist.view.insertText("é", replacementRange: noRange)
    #expect(typist.text == "café")
}

@MainActor
@Test func typingThroughASuggestionIsOneUndo() throws {
    let typist = try Typist("")
    typist.session.perform(.insertText("m"))
    typist.show("much", typed: 2, from: 0)
    typist.end(with: "mud")
    #expect(typist.text == "mud")
    typist.session.perform(.undo)
    #expect(typist.text == "")
    #expect(typist.view.string == "")
}

/// A key can arrive before the system ends unfinished text by itself.
@MainActor
@Test(arguments: [("deleteWordBackward:", "Thank you very "), ("deleteToBeginningOfLine:", ""), ("transpose:", "Thank you very um"), ("moveLeft:", "Thank you very mu")])
func keysWorkOnWhatWasTypedDuringASuggestion(key: String, text: String) throws {
    let typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.view.doCommand(by: Selector(key))
    #expect(typist.text == text)
    #expect(typist.view.string == text)
    #expect(!typist.view.isComposing)
    #expect(typist.view.selectedRange() == NSRange(typist.session.selection))
}

@MainActor
@Test func aMenuCommandDuringASuggestionLeavesTheTextAsItIsInTheDocument() throws {
    let typist = try Typist("Thank you very m")
    typist.show("much", typed: 2, from: 15)
    typist.view.uppercaseWord(nil)
    #expect(typist.view.string == typist.text)
    #expect(!typist.view.isComposing)
}
