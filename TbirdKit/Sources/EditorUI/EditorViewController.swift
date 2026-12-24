import AppKit
import EditorCore

/// Shows a session's document and keeps the text view in step with it.
public final class EditorViewController: NSViewController {
    public let session: EditorSession
    private let textView: EditorTextView
    private let renderer = DocumentRenderer()
    private var shown: [DocumentRenderer.RenderedBlock] = []

    public init(session: EditorSession) {
        self.session = session
        textView = EditorTextView(session: session)
        super.init(nibName: nil, bundle: nil)
        textView.restoreText = { [weak self] in self?.showDocument(checkingEverything: true) }
        showDocument(checkingEverything: true)
        session.observe { [weak self] event in
            switch event {
            case .contentChanged: self?.showDocument()
            case .selectionChanged: self?.showSelection()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func loadView() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 820, height: 620))
        scrollView.hasVerticalScroller = true
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        scrollView.documentView = textView
        view = scrollView
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(textView)
    }

    /// Updates only the blocks that changed.
    private func showDocument(checkingEverything: Bool = false) {
        guard let storage = textView.textStorage else { return }
        let new = renderer.blocks(of: session.document)
        let old = checkingEverything ? [] : shown
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let suffix = min(zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count, min(old.count, new.count) - prefix)
        let start = old[..<prefix].reduce(0) { $0 + $1.length }
        let end = storage.length - old.suffix(suffix).reduce(0) { $0 + $1.length }
        let text = NSMutableAttributedString()
        for block in new[prefix..<(new.count - suffix)] { text.append(renderer.render(block)) }

        textView.isApplyingChange = true
        storage.beginEditing()
        storage.update(NSRange(location: start, length: end - start), to: text)
        storage.endEditing()
        textView.isApplyingChange = false
        shown = new
        showSelection()
        textView.didChangeText()
    }

    private func showSelection() {
        let item = session.selectedParagraphs[0]
        let range = NSRange(session.selection)
        let isLast = item.end == session.document.length
        let marker = isLast ? shown.last?.markers.last ?? nil : nil
        let cell: CellFormat? = if case .cell(let block, let row, let column, _) = item.location {
            session.document.table(at: block)?.rows[row][column].format
        } else {
            nil
        }
        textView.isApplyingChange = true
        if textView.selectedRange() != range {
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }
        let attributes = renderer.typingAttributes(session.directFormat, in: item.paragraph.format, cell: cell, marker: marker)
        textView.typingAttributes = attributes
        textView.isApplyingChange = false
        // An empty last line has no character, so its marker comes from the paragraph itself.
        let layoutManager = textView.layoutManager as? EditorLayoutManager
        layoutManager?.lastLineMarker = isLast && item.length == 0 ? attributes[.listMarker] as? MarkerBox : nil
        layoutManager?.lastLineFont = attributes[.font] as? NSFont
    }
}

private extension NSTextStorage {
    /// Changes a range to match new text while touching as few characters as possible, so that
    /// layout, scrolling, and spelling marks elsewhere are left alone.
    func update(_ range: NSRange, to new: NSAttributedString) {
        let old = Array((string as NSString).substring(with: range).utf16), text = Array(new.string.utf16)
        let prefix = zip(old, text).prefix { $0 == $1 }.count
        let suffix = min(zip(old.reversed(), text.reversed()).prefix { $0 == $1 }.count, min(old.count, text.count) - prefix)
        if prefix + suffix < max(old.count, text.count) {
            replaceCharacters(
                in: NSRange(location: range.location + prefix, length: old.count - prefix - suffix),
                with: new.attributedSubstring(from: NSRange(location: prefix, length: text.count - prefix - suffix))
            )
        }
        new.enumerateAttributes(in: NSRange(location: 0, length: new.length)) { attributes, part, _ in
            let target = NSRange(location: range.location + part.location, length: part.length)
            var effective = NSRange()
            let current = self.attributes(at: target.location, longestEffectiveRange: &effective, in: target)
            if effective != target || !(current as NSDictionary).isEqual(to: attributes) { setAttributes(attributes, range: target) }
        }
    }
}
