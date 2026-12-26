import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
@Test func aLinkGoesToAnAddressOrAHeading() throws {
    var title = Paragraph("Plans")
    title.format.style = .heading1
    let session = EditorSession(document: RichDocument([.paragraph(title), .paragraph(Paragraph("see here"))]))
    session.perform(.select(10..<14))
    session.perform(.setLink("https://example.com"))
    let fields = LinkFields(session)
    #expect(fields.address.stringValue == "https://example.com" && fields.heading.indexOfSelectedItem == 0)

    fields.heading.selectItem(at: 1)
    fields.heading.sendAction(fields.heading.action, to: fields.heading.target)
    #expect(fields.address.stringValue.isEmpty, "The address does not count anymore")
    #expect(session.perform(try #require(fields.command)))
    #expect(session.document.position(ofLink: try #require(session.selectedLink)) == 0)

    let again = LinkFields(session)
    #expect(again.address.stringValue.isEmpty && again.heading.indexOfSelectedItem == 1)
    again.address.stringValue = "example.org"
    again.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    #expect(again.heading.indexOfSelectedItem == 0)
    #expect(session.perform(try #require(again.command)) && session.selectedLink == "https://example.org")

    again.address.stringValue = ""
    #expect(again.command == nil)
}
