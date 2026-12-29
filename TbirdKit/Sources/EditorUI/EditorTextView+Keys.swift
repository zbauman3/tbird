import AppKit

/// Lets a feature that the editor does not know take key presses. See `EditorViewController.interceptKey`.
extension EditorTextView {
    /// Shortcuts come here first, before the menu bar sees them, and whatever in the window has the keyboard.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, window?.firstResponder === self, isIntercepted(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !isIntercepted(event) { super.keyDown(with: event) }
    }

    private func isIntercepted(_ event: NSEvent) -> Bool {
        guard interceptKey(event) else { return false }
        // Nothing will finish an accent or Japanese input now. Speech goes on without the keyboard.
        if composition?.isSpeech != true { finishInput(for: .command) }
        return true
    }
}
