import AppKit
import EditorCore

/// The content of a document window: the editor, and the bars below it. `FormatBarController` puts
/// the controls above it.
public final class DocumentViewController: NSSplitViewController {
    public let editor: EditorViewController
    private let content: NSSplitViewItem
    private var bottomBars: [(bar: NSSplitViewItemAccessoryViewController, isNeeded: @MainActor () -> Bool)] = []

    public init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        editor = EditorViewController(session: session, clipboardFormats: clipboardFormats)
        content = NSSplitViewItem(viewController: editor)
        super.init(nibName: nil, bundle: nil)
        content.minimumThickness = FormatBarController.minimumWidth
        addSplitViewItem(content)
    }

    /// Controls above the text can take several rows. The window keeps room for some text below them, and grows if it
    /// has to. In full screen it cannot, and then the controls win.
    static let minimumTextHeight: CGFloat = 120

    public override func viewDidLoad() {
        super.viewDidLoad()
        let room = editor.view.safeAreaLayoutGuide.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumTextHeight)
        room.priority = .required - 1
        room.isActive = true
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

    /// Lets menus reach the editor while a control in one of the bars has the keyboard.
    public override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        editor.responds(to: action) ? editor : super.supplementalTarget(forAction: action, sender: sender)
    }
}
