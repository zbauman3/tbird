import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Changes that macOS makes to text by itself, from its own menus and panels.
@MainActor
struct SystemChangesTests {
    let session = EditorSession(document: RichDocument(text: "He said \"hi\" -- see www.apple.com"))
    let view: EditorTextView
    let window: NSWindow

    init() {
        let controller = EditorViewController(session: session)
        window = NSWindow(contentViewController: controller)
        view = controller.textView
    }

    /// What the buttons of the Substitutions panel do, and the items of the contextual menu.
    @Test func substitutionsAreOneStep() {
        let before = session.document
        session.perform(.selectAll)
        view.checkTextInSelection(nil)
        #expect(session.document.text == "He said “hi” — see www.apple.com")
        #expect(view.string == session.document.text)
        #expect(session.document.linkRange(at: 25) == 19..<32)
        session.perform(.undo)
        #expect(session.document == before)
        view.checkTextInDocument(nil)
        #expect(session.document.text == "He said “hi” — see www.apple.com")
    }

    @Test func aMenuItemMakesOneKindOfSubstitution() {
        session.perform(.selectAll)
        view.perform(Selector(("replaceDashesInSelection:")), with: nil)
        #expect(session.document.text == "He said \"hi\" — see www.apple.com")
    }

    @Test func choosingAWordIsOneStep() {
        session.perform(.select(7..<7))
        func choose(_ word: String, _ movement: NSTextMovement, isFinal: Bool) {
            view.insertCompletion(word, forPartialWordRange: NSRange(location: 3, length: 4), movement: movement.rawValue, isFinal: isFinal)
        }
        let before = session.document
        choose("saidest", .down, isFinal: false)
        #expect(view.string.hasPrefix("He saidest \"hi\""))
        choose("saids", .down, isFinal: false)
        #expect(view.string.hasPrefix("He saids \"hi\""))
        choose("saids", .return, isFinal: true)
        #expect(session.document.text.hasPrefix("He saids \"hi\""))
        #expect(session.selection == 8..<8)
        session.perform(.undo)
        #expect(session.document == before)

        choose("saidest", .down, isFinal: false)
        choose("said", .cancel, isFinal: true)
        #expect(session.document == before)
        #expect(!session.canPerform(.undo))
    }

    @Test func theContextualMenuOnlyHasWhatDocumentsCanKeep() throws {
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: NSPoint(x: 60, y: 60), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try #require(view.menu(for: event))
        #expect(menu.items.contains { $0.action == #selector(NSText.paste(_:)) })
        #expect(!menu.items.contains { $0.submenu?.items.contains { $0.action == #selector(NSTextView.changeLayoutOrientation(_:)) } == true })
    }
}
