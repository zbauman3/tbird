import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Speech and AI apps can change the text while someone selects some of it with the mouse.
@MainActor @Suite struct MouseTests {
    let session = EditorSession(document: RichDocument(text: "One two three\nFour five six"))
    let controller: EditorViewController
    let window: NSWindow
    var view: EditorTextView { controller.textView }

    init() {
        controller = EditorViewController(session: session)
        window = NSWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        // The button is pressed on "five".
        view.press = .init(position: 20)
    }

    @Test func aDragStaysWhereItBegan() {
        session.perform(.replaceText([TextReplacement(0..<3, with: "Twenty-one")]))
        #expect(view.press?.position == 27)
        // The system still counts from the start of the old text.
        let selected = view.selectionRange(forProposedRange: NSRange(20..<22), granularity: .selectByWord)
        #expect(selected.contains(27) && NSMaxRange(selected) <= session.document.length)
    }

    @Test(arguments: [NSSelectionGranularity.selectByCharacter, .selectByWord, .selectByParagraph])
    func aDragSurvivesShorterText(by granularity: NSSelectionGranularity) {
        session.perform(.replaceBlocks([BlockReplacement(0..<2, with: [.paragraph(Paragraph("Hi"))])]))
        let selected = view.selectionRange(forProposedRange: NSRange(20..<22), granularity: granularity)
        #expect(selected.length >= 0 && NSMaxRange(selected) <= 2)
    }

    @Test func wordsStayHiddenUntilTheButtonIsReleased() {
        session.perform(.select(14..<18))
        controller.showSpeech("hello")
        #expect(view.string == session.document.text)
        view.press = nil
        controller.showSpeech("hello there")
        #expect(view.string != session.document.text)
    }
}
