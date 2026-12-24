import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Stands in for what the system sends while something is dragged over the text.
@MainActor
private final class Drag: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?
    let draggingLocation: NSPoint
    let draggingPasteboard: NSPasteboard
    let draggingSource: Any?
    let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
    let draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingSequenceNumber = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    var draggingFormation = NSDraggingFormation.none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1

    init(to position: Int, in view: EditorTextView, from source: Any?, _ pasteboard: NSPasteboard) {
        let window = view.window!
        let caret = view.firstRect(forCharacterRange: NSRange(location: position, length: 0), actualRange: nil)
        draggingDestinationWindow = window
        draggingLocation = window.convertPoint(fromScreen: NSPoint(x: caret.minX, y: caret.midY))
        draggingPasteboard = pasteboard
        draggingSource = source
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

@MainActor
@Test(arguments: [true, false], [true, false])
func draggedTextIsDropped(isFromSameDocument: Bool, isSpeaking: Bool) async throws {
    let session = EditorSession(document: RichDocument(text: "one two three"))
    let controller = DocumentViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    window.setContentSize(NSSize(width: 900, height: 400))
    window.orderBack(nil)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(200))
    let view = controller.editor.textView
    #expect(Set(view.registeredDraggedTypes).isSuperset(of: view.readablePasteboardTypes))

    session.perform(.select(0..<4))
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    #expect(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
    let drag = Drag(to: 13, in: view, from: isFromSameDocument ? view : nil, pasteboard)
    #expect(view.draggingEntered(drag) != [])
    #expect(view.draggingUpdated(drag) != [])
    if isSpeaking { view.showSpeech("words that are longer than the rest") }
    #expect(view.prepareForDragOperation(drag))
    #expect(view.performDragOperation(drag))
    view.concludeDragOperation(drag)
    #expect(session.document.text == (isFromSameDocument ? "two threeone " : "one two threeone "))
    session.perform(.undo)
    #expect(session.document.text == "one two three")
}
