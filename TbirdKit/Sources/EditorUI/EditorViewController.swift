import AppKit
import EditorCore

/// Shows a session's document and keeps the text view in step with it.
public final class EditorViewController: NSViewController, NSMenuItemValidation {
    public let session: EditorSession
    let textView: EditorTextView
    private let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 820, height: 620))
    private let renderer = DocumentRenderer()
    private var shown: DrawnDocument?
    var linkPopover: LinkPopover?

    /// `clipboardFormats` are outside formats to paste and copy, besides rich and plain text.
    public init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        self.session = session
        textView = EditorTextView(session: session, clipboardFormats: clipboardFormats)
        super.init(nibName: nil, bundle: nil)
        // Before there is any text. Outside of a scroll view, all of a document counts as visible, and is laid out.
        prepareScrollView()
        session.finishInput = { [weak textView] in textView?.finishInput(for: $0) }
        textView.restoreText = { [weak self] in self?.showDocument(restoring: $0) }
        showDocument()
        session.observe { [weak self] event in
            switch event {
            case .contentChanged: self?.showDocument()
            case .selectionChanged: self?.showSelection()
            }
            self?.closeLinkPopover()
        }
    }

    /// The same as the up and down arrow keys. Returns whether the cursor moved.
    public func moveLine(_ direction: Direction) -> Bool {
        let before = session.selection
        if direction == .backward { textView.moveUp(nil) } else { textView.moveDown(nil) }
        return session.selection != before
    }

    /// Shows words at the cursor while they are being spoken, or takes them away if there are none. The
    /// document does not change. `replaced` is how many characters before the cursor they stand in for, such as the
    /// space before a comma.
    public func showSpeech(_ words: [Run], replacing replaced: Int = 0) {
        let paragraph = session.firstParagraph.paragraph.format, cell = firstCell
        textView.showSpeech(words.map { ($0.text, renderer.typingAttributes($0.format, in: paragraph, cell: cell, marker: nil)) }, replacing: replaced)
    }

    /// The table cell that the selection starts in.
    private var firstCell: CellFormat? {
        guard case .cell(let block, let row, let column, _) = session.firstParagraph.location else { return nil }
        return session.document.table(at: block)?.rows[row][column].format
    }

    // The clipboard, for controls outside the text view, which select whole words. Each returns `false` if there is nothing to do.

    public func copySelection(withStyles: Bool = true) -> Bool {
        withStyles ? textView.copySelection(to: .general, byWord: true) : textView.copyPlainText(to: .general)
    }

    public func cutSelection() -> Bool {
        textView.cutSelection(to: .general, byWord: true)
    }

    public func paste(withStyles: Bool) -> Bool {
        let types = withStyles ? textView.readablePasteboardTypes : [.string]
        guard NSPasteboard.general.availableType(from: types) != nil else { return false }
        if withStyles { textView.paste(nil) } else { textView.pasteWithoutStyles(nil) }
        return true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func loadView() { view = scrollView }

    private func prepareScrollView() {
        scrollView.contentView = WritingAreaClipView()
        scrollView.drawsBackground = true
        scrollView.backgroundColor = textView.backgroundColor
        scrollView.hasVerticalScroller = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Self.zoomLevels.first!
        scrollView.maxMagnification = Self.zoomLevels.last!
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        scrollView.documentView = textView
        NotificationCenter.default.addObserver(self, selector: #selector(rememberZoom), name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
    }

    /// The view appears again whenever its window comes back from the Dock. Only a new window starts in the text and at the
    /// usual zoom. Later, both stay as they were.
    private var hasAppeared = false

    public override func viewDidAppear() {
        super.viewDidAppear()
        if !hasAppeared { view.window?.makeFirstResponder(textView) }
        hasAppeared = true
    }

    // MARK: Zoom

    static let zoomLevels: [CGFloat] = [0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4]
    private static let zoomSetting = "Zoom"

    /// Called whenever `zoom` is different, however that happened.
    var zoomChanged: () -> Void = {}

    /// How large the document looks. This never changes the document itself.
    var zoom: CGFloat {
        get { scrollView.magnification }
        set {
            scrollView.magnification = newValue
            fitTextToWindow()
            textView.scrollRangeToVisible(textView.selectedRange())
            rememberZoom()
        }
    }

    /// Also called after pinching on a trackpad.
    @objc private func rememberZoom() {
        fitTextToWindow()
        EditorSettings.store.set(Double(zoom), forKey: Self.zoomSetting)
        zoomChanged()
    }

    /// The scroll view only does this when the window changes its size, not when the zoom changes.
    private func fitTextToWindow() {
        textView.setFrameSize(textView.frame.size)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: scrollView.contentView.bounds.minY))
    }

    @objc func zoomIn(_ sender: Any?) { zoom = Self.zoomLevels.first { $0 > zoom + 0.01 } ?? zoom }
    @objc func zoomOut(_ sender: Any?) { zoom = Self.zoomLevels.last { $0 < zoom - 0.01 } ?? zoom }
    @objc func zoomToActualSize(_ sender: Any?) { zoom = 1 }

    /// New windows open at the size that was used last.
    public override func viewWillAppear() {
        super.viewWillAppear()
        guard !hasAppeared else { return }
        let saved = EditorSettings.store.double(forKey: Self.zoomSetting)
        if saved > 0, zoom == 1 {
            scrollView.magnification = saved
            fitTextToWindow()
            zoomChanged()
        }
        // Until all text has a layout, nobody knows how tall it is, and scrolling would stop too early.
        if let container = textView.textContainer { textView.layoutManager?.ensureLayout(for: container) }
    }

    // MARK: Commands

    /// Runs the command carried by a menu item.
    @objc func runCommand(_ sender: Any?) {
        guard let box = (sender as? NSMenuItem)?.representedObject as? CommandBox else { return }
        session.perform(box.command)
    }

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(zoomIn(_:)): return zoom < Self.zoomLevels.last! - 0.01
        case #selector(zoomOut(_:)): return zoom > Self.zoomLevels.first! + 0.01
        case #selector(zoomToActualSize(_:)): return zoom != 1
        case #selector(chooseTableSize(_:)): return session.canPerform(.insertTable(rows: 1, columns: 1))
        case #selector(evenOutColumns(_:)), #selector(chooseRowHeight(_:)): return !session.isReadOnly && session.selectedCells != nil
        case #selector(showWordCount(_:)): return true
        default: break
        }
        // What is left opens something to change the document with.
        if session.isReadOnly, menuItem.representedObject as? CommandBox == nil { return false }
        guard let box = menuItem.representedObject as? CommandBox else { return true }
        menuItem.state = session.isActive(box.command) ? .on : .off
        return session.canPerform(box.command)
    }

    /// Puts the cursor back in the text, such as after using the format bar.
    func focusText() {
        view.window?.makeFirstResponder(textView)
    }

    /// Updates only the blocks that changed. `restored` is where the text on screen was not the document's own.
    private func showDocument(restoring restored: Range<Int>? = nil) {
        guard let storage = textView.textStorage else { return }
        let new = DrawnDocument(session.document)
        var changes = [(text: 0..<storage.length, part: DrawnDocument.Part.blocks(new.document.blocks.indices))], changed: [NSRange] = []
        if let shown, let restored {
            if shown.document == new.document {
                let blocks = new.blocks(around: restored)
                changes = [(new.start(of: blocks.lowerBound)..<new.start(of: blocks.upperBound) + storage.length - new.document.length, .blocks(blocks))]
            }
        } else if let shown {
            changes = new.changes(since: shown).map { (shown.range(of: $0.old), $0.new) }
        }
        let isFirst = shown == nil
        // Text that comes and goes above what someone is reading would move it away.
        var place = isFirst || restored != nil ? nil : textView.readingPlace

        textView.isApplyingChange = true
        storage.beginEditing()
        // From the end, so that earlier ranges stay right.
        for change in changes.reversed() {
            guard let update = storage.update(NSRange(change.text), to: render(change.part, of: new, replacing: change.text, in: storage)) else { continue }
            let start = new.range(of: change.part).lowerBound + update.replaced.location - change.text.lowerBound
            changed.append(NSRange(location: start, length: update.length))
            if let position = place?.position { place?.position = update.moved(position) }
            if let position = textView.press?.position { textView.press = .init(position: update.moved(position), isOutdated: true) }
        }
        storage.endEditing()
        textView.isApplyingChange = false
        shown = new
        // First of all, because a change at the cursor scrolls there.
        if let place { textView.keep(place) }
        showSelection()
        // The text view moves its own selection along with the text, so `showSelection` sees nothing to scroll to.
        if !isFirst, restored == nil, !changed.isEmpty, session.changedAtSelection { textView.scrollRangeToVisible(textView.selectedRange()) }
        textView.didChangeText()
        textView.noticeRejectedFix()
        if !isFirst, restored == nil { textView.recheckSpelling(around: changed) }
    }

    private func render(_ part: DrawnDocument.Part, of drawn: DrawnDocument, replacing range: Range<Int>, in storage: NSTextStorage) -> NSAttributedString {
        switch part {
        case .blocks(let blocks): return renderer.render(blocks, of: drawn)
        case .cell(let block, let row, let column):
            let style = storage.attribute(.paragraphStyle, at: range.lowerBound, effectiveRange: nil) as? NSParagraphStyle
            guard let textBlock = style?.textBlocks.first as? NSTextTableBlock else { preconditionFailure("A cell on screen is always in a table.") }
            return renderer.render(cell: row, column, ofBlock: block, in: textBlock, of: drawn)
        }
    }

    private func showSelection() {
        let item = session.firstParagraph
        let range = NSRange(session.selection)
        let isLast = item.end == session.document.length
        textView.isApplyingChange = true
        if textView.selectedRange() != range {
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }
        let marker: ListMarker? = isLast ? shown?.markers.last ?? nil : nil
        var attributes = renderer.typingAttributes(session.directFormat, in: item.paragraph.format, cell: firstCell, marker: marker)
        // Unfinished text looks like this too. It has to stay in its table cell and keep its list marker,
        // which the line break at the end of the paragraph has.
        if let storage = textView.textStorage, item.end < storage.length {
            for key in [NSAttributedString.Key.paragraphStyle, .listMarker] {
                attributes[key] = storage.attribute(key, at: item.end, effectiveRange: nil)
            }
        }
        textView.typingAttributes = attributes
        textView.isApplyingChange = false
        showLastLine(typed: isLast ? attributes : nil)
        // Nothing else redraws an empty document when only its marker changes.
        if session.document.length == 0 { textView.needsDisplay = true }
    }

    /// An empty last line has no character to carry its marker, so it comes from the paragraph itself,
    /// wherever the cursor is. `typed` is the look of what would be typed there, if the cursor is.
    private func showLastLine(typed: [NSAttributedString.Key: Any]?) {
        guard let layoutManager = textView.layoutManager as? EditorLayoutManager else { return }
        guard case .paragraph(let last) = session.document.blocks.last, last.length == 0 else {
            layoutManager.lastLineMarker = nil
            layoutManager.lastLineAttributes = nil
            return
        }
        let attributes = renderer.typingAttributes(TextFormat(), in: last.format, cell: nil, marker: shown?.markers.last ?? nil)
        layoutManager.lastLineMarker = attributes[.listMarker] as? MarkerBox
        layoutManager.lastLineFont = (typed ?? attributes)[.font] as? NSFont
        // In an empty document the cursor is always there, and the system lays the line out again by itself.
        layoutManager.lastLineAttributes = session.document.isEmpty ? nil : (typed ?? attributes).filter { $0.key != .listMarker }
    }
}

/// Characters that were replaced in the text on screen.
private struct TextChange {
    let replaced: NSRange
    /// How many characters are there now.
    let length: Int

    /// A place stays at the same text, or in about the same part of text that was replaced.
    func moved(_ position: Int) -> Int {
        if position <= replaced.location { return position }
        if position >= NSMaxRange(replaced) { return position + length - replaced.length }
        return replaced.location + (position - replaced.location) * length / replaced.length
    }
}

private extension NSTextStorage {
    /// Changes a range to match new text while touching as few characters as possible, so that
    /// layout, scrolling, and spelling marks elsewhere are left alone. Returns `nil` if only the looks differed.
    func update(_ range: NSRange, to new: NSAttributedString) -> TextChange? {
        let current = mutableString.substring(with: range)
        var change: TextChange?
        if !(current as NSString).isEqual(to: new.string) {
            let old = Array(current.utf16), text = Array(new.string.utf16)
            let prefix = zip(old, text).prefix { $0 == $1 }.count
            let suffix = min(zip(old.reversed(), text.reversed()).prefix { $0 == $1 }.count, min(old.count, text.count) - prefix)
            let replaced = NSRange(location: range.location + prefix, length: old.count - prefix - suffix)
            let length = text.count - prefix - suffix
            replaceCharacters(in: replaced, with: new.attributedSubstring(from: NSRange(location: prefix, length: length)))
            change = TextChange(replaced: replaced, length: length)
        }
        new.enumerateAttributes(in: NSRange(location: 0, length: new.length)) { attributes, part, _ in
            let target = NSRange(location: range.location + part.location, length: part.length)
            var effective = NSRange()
            let current = self.attributes(at: target.location, longestEffectiveRange: &effective, in: target)
            if effective != target || !(current as NSDictionary).isEqual(to: attributes) { setAttributes(attributes, range: target) }
        }
        return change
    }
}
