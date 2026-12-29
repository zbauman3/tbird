import AppKit
import EditorCore

/// Control-K, Command-Delete, and Control-Y. The system keeps what such keys delete, but only if a text view
/// takes it out by itself.
extension EditorTextView {
    /// For all windows, as everywhere on the Mac. `moment` is when it was deleted, and `place` is in which text.
    private static var killed = (text: "", place: ObjectIdentifier?.none, moment: EditorSession.Moment?.none)

    override func deleteToEndOfLine(_ sender: Any?) { kill { super.deleteToEndOfLine(sender) } }
    override func deleteToEndOfParagraph(_ sender: Any?) { kill { super.deleteToEndOfParagraph(sender) } }
    override func deleteToBeginningOfLine(_ sender: Any?) { kill { super.deleteToBeginningOfLine(sender) } }
    override func deleteToBeginningOfParagraph(_ sender: Any?) { kill { super.deleteToBeginningOfParagraph(sender) } }
    override func deleteToMark(_ sender: Any?) { kill { super.deleteToMark(sender) } }

    override func yank(_ sender: Any?) {
        // Something may have been deleted in a text field.
        if Self.killed.text.isEmpty { super.yank(sender) } else { session.perform(.insertText(Self.killed.text)) }
    }

    /// Keeps what gets deleted. Pressing the keys again right away adds to it.
    private func kill(_ delete: () -> Void) {
        let old = session.document, cursor = session.selection.lowerBound, place = ObjectIdentifier(session)
        let goesOn = Self.killed.place == place && Self.killed.moment == session.moment
        delete()
        let start = session.selection.lowerBound, count = old.length - session.document.length
        guard count > 0 else { return }
        let deleted = old.content(in: start..<start + count).text
        let before = goesOn ? Self.killed.text : ""
        Self.killed = (start < cursor ? deleted + before : before + deleted, place, session.moment)
    }
}
