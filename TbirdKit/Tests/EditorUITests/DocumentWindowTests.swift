import AppKit
import EditorCore
import Testing
@testable import EditorUI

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

/// The view appears again when a window comes back from the Dock, or when its app is shown again.
@MainActor
@Test func aWindowComesBackTheWayItWas() throws {
    let controller = EditorViewController(session: EditorSession(document: RichDocument(text: "one two")))
    let window = NSWindow(contentViewController: controller)
    func appear() {
        controller.viewWillAppear()
        controller.viewDidAppear()
    }
    appear()
    #expect(window.firstResponder is EditorTextView, "A new window is ready for typing")

    let field = NSTextField(string: "")
    window.contentView?.addSubview(field)
    window.makeFirstResponder(field)
    let zoom = controller.zoom, saved = EditorSettings.store.object(forKey: "Zoom")
    defer { EditorSettings.store.set(saved, forKey: "Zoom") }
    // As if someone zoomed in another window.
    EditorSettings.store.set(zoom + 0.5, forKey: "Zoom")
    appear()
    #expect(!(window.firstResponder is EditorTextView))
    #expect(controller.zoom == zoom)
}
