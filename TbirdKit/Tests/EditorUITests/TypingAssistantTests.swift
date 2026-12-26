import AppKit
import EditorCore
import Testing
@testable import EditorUI

@Suite struct TypingAssistantTests {
    private let assistant = TypingAssistant(
        shortcuts: { ["omw": "on my way", ":)": "🙂"] },
        correction: { ["teh": "the", "Teh": "The"][$0] }
    )

    /// Types text one character at a time, applying each change.
    private func typed(_ text: String) -> String {
        var result = ""
        for character in text {
            result.append(character)
            for case .replace(let range, let new) in assistant.changes(afterTyping: result) {
                result = (result as NSString).replacingCharacters(in: NSRange(range), with: new)
            }
        }
        return result
    }

    @Test(arguments: [
        ("I saw teh dog", "I saw the dog"),
        ("teh dog", "The dog"),
        ("Yes. teh dog? no! (yes) ", "Yes. The dog? No! (Yes) "),
        ("Fruit, e.g. apples and Dr. smith ", "Fruit, e.g. apples and Dr. smith "),
        ("iPhone is", "iPhone is"),
        ("\"it's\" ('a') ", "\u{201C}It\u{2019}s\u{201D} (\u{2018}a\u{2019}) "),
        ("One--two --- ", "One\u{2014}two --- "),
        ("Now, omw, bye :) ", "Now, on my way, bye 🙂 "),
        ("End  next", "End. next"),
        ("- one", "- one"),
        ("😀 teh ", "😀 the "),
    ])
    func fixes(input: String, expected: String) {
        #expect(typed(input) == expected)
    }

    @Test func findsAddresses() {
        #expect(assistant.changes(afterTyping: "see example.com, ") == [.link(4..<15, "https://example.com")])
        #expect(assistant.changes(afterTyping: "me@example.com ") == [.link(0..<14, "mailto:me@example.com")])
        #expect(assistant.changes(afterTyping: "Hello.there ").isEmpty)
    }

    @Test func aHyphenStartsAListOnlyAtTheStart() {
        #expect(assistant.changes(afterTyping: "- ") == [.list(0..<2, .bulleted)])
        for text in ["-", "a - ", " - ", "-- "] { #expect(!assistant.changes(afterTyping: text).contains(.list(0..<2, .bulleted))) }
    }

    @Test func everythingCanBeTurnedOff() {
        var off = assistant
        off.options = .init(spelling: false, capitals: false, quotes: false, dashes: false, shortcuts: false, periods: false, links: false)
        for text in ["teh ", "\"", "a--b", "omw ", "a  ", "example.com "] { #expect(off.changes(afterTyping: text).isEmpty) }
    }
}

@MainActor
@Test func aFixCanBeUndoneAndStaysUndone() throws {
    let name = "tbird-tests"
    EditorSettings.store = try #require(UserDefaults(suiteName: name))
    defer {
        EditorSettings.store.removePersistentDomain(forName: name)
        EditorSettings.store = .standard
    }
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let session = EditorSession(undoManager: undoManager)
    let controller = EditorViewController(session: session)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    view.isAutomaticQuoteSubstitutionEnabled = true
    view.isAutomaticLinkDetectionEnabled = true
    let type = { (text: String) in
        for character in text { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }
    type("I say \"")
    #expect(session.document.text.hasSuffix("\u{201C}"))
    session.perform(.undo)
    #expect(session.document.text == "I say \"")
    type("Hi example.com now")
    #expect(session.document.text == "I say \"Hi example.com now")
    #expect(session.document.linkRange(at: 12) == 10..<21)
    #expect(session.document.linkRange(at: 23) == nil)
    #expect(session.selection.lowerBound == session.document.length)
    // The same thing at the same place, but this time nobody undid it.
    session.perform(.select(6..<7))
    view.deleteBackward(nil)
    type("\"")
    #expect(session.document.text == "I say \u{201C}Hi example.com now")
    view.deleteBackward(nil)
    type("\"")
    #expect(session.document.text == "I say \u{201C}Hi example.com now")
    withExtendedLifetime(controller) {}
}

@MainActor
@Suite struct ListTypingTests {
    private let session: EditorSession
    private let controller: EditorViewController
    private var kinds: [ListKind?] { session.document.paragraphs.map { $0.paragraph.format.list?.kind } }

    init() {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        session = EditorSession(undoManager: undoManager)
        controller = EditorViewController(session: session)
    }

    private func type(_ text: String) {
        for character in text {
            controller.textView.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    @Test func aHyphenAndASpaceStartABulletedList() {
        type("Things")
        controller.textView.insertNewline(nil)
        type("- 12")
        controller.textView.insertNewline(nil)
        type("34")
        #expect(session.document.text == "Things\n12\n34")
        #expect(controller.textView.string == session.document.text)
        #expect(kinds == [nil, .bulleted, .bulleted])
        #expect(session.selection == 12..<12)
    }

    @Test func undoingLeavesTheHyphen() {
        type("- ")
        #expect(kinds == [.bulleted])
        session.perform(.undo)
        #expect(session.document.text == "- ")
        #expect(kinds == [nil])
        #expect(session.selection == 2..<2)
        type("12")
        #expect(session.document.text == "- 12")
        #expect(kinds == [nil])
    }

    @Test func textAfterTheCursorBecomesTheItem() {
        type("12")
        session.perform(.select(0..<0))
        type("- ")
        #expect(session.document.text == "12")
        #expect(kinds == [.bulleted])
        #expect(session.selection == 0..<0)
    }

    @Test func listsKeepTheirKindAndTheirHyphens() {
        session.perform(.toggleList(.numbered))
        type("- ")
        #expect(session.document.text == "- ")
        #expect(kinds == [.numbered])
    }

    @Test func boldStaysOn() {
        session.perform(.toggle(.bold))
        type("- 12")
        #expect(session.document.text == "12")
        session.perform(.selectAll)
        #expect(session.isOn(.bold))
    }
}
