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
}
