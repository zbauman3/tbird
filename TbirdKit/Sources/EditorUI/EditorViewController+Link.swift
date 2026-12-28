import AppKit
import EditorCore
import SwiftUI

final class LinkPopover: NSPopover {
    /// Where the cursor was before a whole link was selected.
    var selectionBefore = 0..<0
}

/// Adding and changing links, in a popover at the text they are about.
extension EditorViewController {
    @objc func editLink(_ sender: Any?) {
        guard view.window != nil, linkPopover == nil else { return }
        session.endTyping()
        let before = session.selection
        if let link = session.linkAroundSelection { session.perform(.select(link)) }
        let range = textView.selectedRange()
        textView.scrollRangeToVisible(range)
        let popover = LinkPopover()
        popover.selectionBefore = before
        // Stays while the user copies an address in another app.
        popover.behavior = .semitransient
        popover.delegate = self
        let content = NSHostingController(rootView: LinkEditor(draft: LinkDraft(session)) { [weak self] command in
            self?.closeLinkPopover()
            self?.session.perform(command)
        } cancel: { [weak popover] in
            popover?.close()
        })
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        linkPopover = popover
        popover.show(relativeTo: textView.anchor(for: range), of: textView, preferredEdge: .maxY)
    }

    /// Also when the text or the selection changes, because the popover is about what was selected.
    func closeLinkPopover() {
        guard let popover = linkPopover else { return }
        linkPopover = nil
        popover.close()
        focusText()
    }
}

extension EditorViewController: NSPopoverDelegate {
    /// Escape and clicks elsewhere close the popover without asking anyone. `closeLinkPopover` has let go of it already.
    public func popoverWillClose(_ notification: Notification) {
        guard let popover = linkPopover, notification.object as? NSPopover === popover else { return }
        linkPopover = nil
        // Otherwise the next key would replace the whole link.
        session.perform(.select(popover.selectionBefore))
        focusText()
    }
}

extension EditorTextView {
    /// Where to point at a range: its first line on screen, or the cursor.
    func anchor(for range: NSRange) -> NSRect {
        guard let window else { return visibleRect }
        var line = NSRange()
        var start = range
        let first = firstRect(forCharacterRange: range, actualRange: &line)
        var rect = convert(window.convertFromScreen(first), from: nil)
        // The start of a long selection can be above what is visible.
        while !rect.intersects(visibleRect.insetBy(dx: -1, dy: 0)), NSMaxRange(line) < NSMaxRange(range), line.length > 0 {
            start = NSRange(location: NSMaxRange(line), length: NSMaxRange(range) - NSMaxRange(line))
            rect = convert(window.convertFromScreen(firstRect(forCharacterRange: start, actualRange: &line)), from: nil)
        }
        // A popover takes an empty area for the whole view.
        rect.size.width = max(rect.width, 1)
        rect.size.height = max(rect.height, 1)
        return rect
    }
}
