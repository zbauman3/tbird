import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
@Suite struct LinkEditorTests {
    @Test func startsWithWhatIsSelected() {
        let session = EditorSession(document: RichDocument(text: "see site now\nmore"))
        var draft = LinkDraft(session)
        #expect(draft.text.isEmpty && draft.address.isEmpty && !draft.isEditing && draft.command == nil)
        draft.address = "example"
        #expect(draft.command == nil, "Not an address yet")
        draft.address = "example.com"
        #expect(draft.command == .writeLink(nil, to: .address("example.com")))

        session.perform(.select(4..<8))
        draft = LinkDraft(session)
        #expect(draft.text == "site" && draft.address.isEmpty)
        draft.address = " example.com "
        draft.text = "page"
        #expect(session.perform(draft.command!) && session.document.text == "see page now\nmore")

        session.perform(.select(4..<8))
        draft = LinkDraft(session)
        #expect(draft.text == "page" && draft.address == "https://example.com" && draft.isEditing)
        draft.address = ""
        #expect(draft.command == nil, "Only the button removes a link")
        session.perform(.writeLink(nil, to: nil))
        #expect(session.document.linkRange(at: 6) == nil && session.document.text == "see page now\nmore")

        session.perform(.selectAll)
        draft = LinkDraft(session)
        #expect(!draft.canEditText && draft.text == "see page now more")
        draft.address = "example.com"
        #expect(session.perform(draft.command!) && session.document.text == "see page now\nmore")
    }

    @Test func linksToHeadings() throws {
        let headings = ["Plans", "Plans"].map { text in
            var heading = Paragraph(text)
            heading.format.style = .heading1
            return Block.paragraph(heading)
        }
        let session = EditorSession(document: RichDocument(headings + [.paragraph(Paragraph("see here"))]))
        session.perform(.select(16..<20))
        var draft = LinkDraft(session)
        draft.choose(draft.outline[1])
        #expect(draft.address == "#Plans")
        session.perform(try #require(draft.command))
        session.perform(.select(16..<20))
        #expect(session.document.position(ofLink: try #require(session.selectedLink)) == 6, "The one that was picked")
        draft = LinkDraft(session)
        #expect(draft.address == "#Plans" && draft.command == .writeLink(nil, to: .heading(at: 6)))
        draft.address = "#plans"
        #expect(draft.command == .writeLink(nil, to: .heading(at: 0)), "Typed, it is the first one with that title")
        draft.address = "#nothing"
        #expect(draft.command == nil)
    }

    @Test func opensAtTheTextAndSelectsAWholeLink() throws {
        let session = EditorSession(document: RichDocument(text: "see site now"))
        let editor = EditorViewController(session: session)
        let window = NSWindow(contentViewController: editor)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 700, height: 500))
        window.orderFront(nil)
        defer { window.close() }
        session.perform(.addLink("example.com", to: 4..<8))
        session.perform(.select(6..<6))
        editor.editLink(nil)
        #expect(session.selection == 4..<8 && editor.linkPopover?.isShown == true)
        editor.linkPopover?.close()
        #expect(session.selection == 6..<6 && editor.linkPopover == nil, "Cancelling leaves the cursor where it was")
        editor.editLink(nil)
        // The text changed, such as by voice, so the popover would be about something else.
        session.perform(.select(0..<0))
        #expect(editor.linkPopover == nil)
        editor.editLink(nil)
        let popover = try #require(editor.linkPopover)
        #expect(popover.positioningRect.width > 0 && popover.positioningRect.width < 5 && session.selection == 0..<0)
        editor.closeLinkPopover()
        #expect(session.document.text == "see site now")
    }
}
