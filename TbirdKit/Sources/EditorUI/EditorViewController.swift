import AppKit
import EditorCore

/// Shows a document's content in an editable text view.
public final class EditorViewController: NSViewController {
    private let textView = NSTextView(usingTextLayoutManager: true)

    /// The content currently shown in the editor, including the user's edits.
    public var content: EditorContent {
        get { EditorContent(text: textView.string) }
        set { textView.string = newValue.text }
    }

    public init(content: EditorContent) {
        super.init(nibName: nil, bundle: nil)
        textView.string = content.text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func loadView() {
        textView.allowsUndo = true
        textView.isRichText = false
        textView.usesFindBar = true
        textView.font = .preferredFont(forTextStyle: .body)
        textView.textContainerInset = NSSize(width: 24, height: 24)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 720, height: 540))
        scrollView.hasVerticalScroller = true
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        scrollView.documentView = textView
        view = scrollView
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(textView)
    }
}
