import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// The outline shows a message when there are no headings, and a list when there are some. Neither
/// may change the size of the window, or limit how the person can resize it.
@MainActor
@Test(arguments: [false, true])
func openingTheOutlineKeepsTheWindowSize(hasHeading: Bool) async throws {
    let format = hasHeading ? ParagraphFormat(style: .heading1) : ParagraphFormat()
    let session = EditorSession(document: RichDocument([.paragraph(Paragraph(hasHeading ? "Top" : "", format: format))]))
    let controller = DocumentViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    window.styleMask.insert([.resizable, .fullSizeContentView])
    window.setContentSize(NSSize(width: 1120, height: 720))
    window.orderBack(nil)
    defer { window.close() }

    func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
        window.layoutIfNeeded()
    }
    let size = window.frame.size
    let sidebar = try #require(controller.splitViewItems.first)
    controller.toggleSidebar(nil)
    try await settle()
    #expect(!sidebar.isCollapsed)
    #expect(window.frame.size == size)

    // The message and the list swap places while the outline is open.
    session.perform(.selectAll)
    session.perform(.formatParagraphs(.style(hasHeading ? .normal : .heading1)))
    session.perform(.insertText("New"))
    try await settle()
    #expect(window.frame.size == size)

    window.setContentSize(NSSize(width: 1300, height: 900))
    try await settle()
    #expect(window.contentView?.frame.size == NSSize(width: 1300, height: 900))

    controller.toggleSidebar(nil)
    try await settle()
    #expect(window.contentView?.frame.size == NSSize(width: 1300, height: 900))
}

@MainActor @Observable
private final class Need { var isThere = false }

private final class TestBar: NSSplitViewItemAccessoryViewController {
    var wasHiddenBeforeItWasAdded = false
    override var isHidden: Bool { didSet { if isHidden, parent == nil { wasHiddenBeforeItWasAdded = true } } }
}

/// The system puts nothing behind a bar that was hidden when it was added, so the document's text would show through it.
@MainActor
@Test func aBottomBarIsAddedOnceItIsNeeded() async throws {
    let controller = DocumentViewController(session: EditorSession())
    let content = try #require(controller.splitViewItems.last)
    let bar = TestBar()
    bar.view = NSView()
    let need = Need()
    controller.addBottomBar(bar) { need.isThere }
    #expect(content.bottomAlignedAccessoryViewControllers.isEmpty)

    for isThere in [true, false, true] {
        need.isThere = isThere
        for _ in 0..<100 where bar.isHidden == isThere || content.bottomAlignedAccessoryViewControllers.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(content.bottomAlignedAccessoryViewControllers == [bar])
        #expect(bar.isHidden == !isThere)
        #expect(!bar.wasHiddenBeforeItWasAdded)
    }
}
