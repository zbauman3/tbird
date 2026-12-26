import AppKit
import EditorCore

/// The content of a document window: the editor, and the bars above and below it.
public final class DocumentViewController: NSSplitViewController {
    public let editor: EditorViewController
    private let content: NSSplitViewItem
    let note: DocumentNote
    private var bottomBars: [(bar: NSSplitViewItemAccessoryViewController, isNeeded: @MainActor () -> Bool)] = []

    public init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        editor = EditorViewController(session: session, clipboardFormats: clipboardFormats)
        content = NSSplitViewItem(viewController: editor)
        note = DocumentNote(editor: editor)
        super.init(nibName: nil, bundle: nil)
        let formatBar = FormatBar(editor: editor)
        content.addTopAlignedAccessoryViewController(formatBar)
        content.addTopAlignedAccessoryViewController(NoteBarController(note: note))
        // Narrow enough for small windows, but never so narrow that it cuts off the format bar.
        content.minimumThickness = max(320, formatBar.view.fittingSize.width)
        addSplitViewItem(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Adds a bar below the text, for features that the editor does not know. It is there while
    /// `isNeeded` is true, which must only depend on observable values.
    public func addBottomBar(_ bar: NSSplitViewItemAccessoryViewController, while isNeeded: @escaping @MainActor () -> Bool) {
        bottomBars.append((bar, isNeeded))
        showBottomBars()
    }

    private func showBottomBars() {
        withObservationTracking {
            for (bar, isNeeded) in bottomBars {
                let isNeeded = isNeeded()
                if content.bottomAlignedAccessoryViewControllers.contains(bar) {
                    bar.isHidden = !isNeeded
                } else if isNeeded {
                    // Not before, because the system puts nothing behind a bar that was hidden when it was added.
                    // The text would show through it.
                    content.addBottomAlignedAccessoryViewController(bar)
                }
            }
        } onChange: { [weak self] in
            // This runs just before the change.
            Task { @MainActor in self?.showBottomBars() }
        }
    }

    /// Tells the user about a change that they did not make, with ways to see it and to undo it.
    /// `range` is where it is. Call this right after the change.
    public func showNote(_ message: String, about range: Range<Int>) { note.show(message, about: range) }

    /// Lets menus and the toolbar reach the editor while a control in one of the bars has the keyboard.
    public override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        editor.responds(to: action) ? editor : super.supplementalTarget(forAction: action, sender: sender)
    }
}
