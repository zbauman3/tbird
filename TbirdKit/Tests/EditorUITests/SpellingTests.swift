import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Text also changes without typing: through voice commands, replacing, and undo. Mistakes have to be
/// marked then, too.
@MainActor
@Suite(.enabled(if: NSSpellChecker.shared.language().hasPrefix("en"), "The words are English"))
struct SpellingTests {
    let session = EditorSession()
    let view: EditorTextView
    let window: NSWindow

    init() throws {
        let controller = EditorViewController(session: session)
        window = NSWindow(contentViewController: controller)
        window.setContentSize(NSSize(width: 700, height: 400))
        view = controller.textView
        view.isContinuousSpellCheckingEnabled = true
    }

    private var marked: [String] {
        guard let layout = view.layoutManager else { return [] }
        let all = NSRange(location: 0, length: (view.string as NSString).length)
        var words: [String] = [], position = 0
        while position < all.length {
            var range = NSRange()
            let state = layout.temporaryAttribute(.spellingState, atCharacterIndex: position, longestEffectiveRange: &range, in: all)
            if state as? Int ?? 0 != 0 { words.append((view.string as NSString).substring(with: range)) }
            position = NSMaxRange(range)
        }
        return words
    }

    /// Checking happens in the background, and the system may check once more after that.
    private func expectMarks(_ words: [String], _ location: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<50 where marked != words { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(600))
        #expect(marked == words, sourceLocation: location)
    }

    @Test func marksFollowCommands() async throws {
        session.perform(.insertText("some wrods and cake "))
        try await expectMarks(["wrods"])
        session.perform(.replaceAll(FindQuery("cake"), with: "caek"))
        try await expectMarks(["wrods", "caek"])
        session.perform(.replaceAll(FindQuery("wrods"), with: "words"))
        try await expectMarks(["caek"])
        session.perform(.undo)
        try await expectMarks(["wrods", "caek"])
    }

    @Test func marksWholeWordsAtTheCursor() async throws {
        session.perform(.insertText("say anything"))
        try await expectMarks([])
        session.perform(.insertText("nobody is lookng "))
        try await expectMarks(["anythingnobody", "lookng"])
        session.perform(.select(4..<4))
        session.perform(.insertText("x"))
        try await expectMarks(["xanythingnobody", "lookng"])
    }

    /// The system takes a single word for one of another language, such as "myy" for Finnish.
    @Test(arguments: ["teh", "myy", "supermicro"]) func wordsAreCheckedInTheLanguageOfTheText(word: String) throws {
        session.perform(.insertText("This is \(word) first test of the new system"))
        let place = NSRange(location: 8, length: word.count), kinds = NSTextCheckingResult.CheckingType.spelling.rawValue
        view.handleTextCheckingResults(
            [.spellCheckingResult(range: place)], forRange: place, types: kinds, orthography: .defaultOrthography(forLanguage: "en"), wordCount: 1)
        view.setSpellingState(NSAttributedString.SpellingState.spelling.rawValue, range: place)
        // The system clears what it is about to check, which can be a part of the word.
        view.setSpellingState(0, range: NSRange(location: 0, length: place.location + 2))
        #expect(marked == [word])
        // These results are too late.
        view.handleTextCheckingResults(
            [.spellCheckingResult(range: NSRange(location: 0, length: 4))], forRange: place, types: kinds, orthography: .defaultOrthography(forLanguage: "en"), wordCount: 1)
        #expect(marked == [word])
    }

    /// Checking takes a moment, and dictation moves the text meanwhile. Marks once ended up on other words.
    @Test(arguments: [0, 20, 60, 215]) func marksStayOnTheirWordsWhileDictating(pause: Int) async throws {
        for phrase in ["My first test with the new system", "\n\n", "For three decades, supermicro rose side by side", "\n\n", "It started supermicro that year in a garage"] {
            var spoken = ""
            for word in phrase.split(separator: " ") {
                spoken += " " + word
                view.showSpeech(spoken)
                try await Task.sleep(for: .milliseconds(pause))
            }
            session.perform(.insertText(phrase))
            try await Task.sleep(for: .milliseconds(pause))
        }
        session.perform(.replaceText([TextReplacement(0..<2, with: "This was myy")]))
        try await expectMarks(["myy", "supermicro", "supermicro"])
    }
}
