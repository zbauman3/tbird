import AppKit
import EditorCore

/// Shows a session's document and keeps the text view in step with it.
public final class EditorViewController: NSViewController, NSMenuItemValidation {
    public let session: EditorSession
    let textView: EditorTextView
    private let renderer = DocumentRenderer()
    private var shown: [DocumentRenderer.RenderedBlock] = []

    /// `clipboardFormats` are outside formats to paste and copy, besides rich and plain text.
    public init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        self.session = session
        textView = EditorTextView(session: session, clipboardFormats: clipboardFormats)
        super.init(nibName: nil, bundle: nil)
        session.finishInput = { [weak textView] in textView?.finishInput(for: $0) }
        textView.restoreText = { [weak self] in self?.showDocument(checkingEverything: true) }
        showDocument(checkingEverything: true)
        session.observe { [weak self] event in
            switch event {
            case .contentChanged: self?.showDocument()
            case .selectionChanged: self?.showSelection()
            }
        }
    }

    /// The same as the up and down arrow keys. Returns whether the cursor moved.
    public func moveLine(_ direction: Direction) -> Bool {
        let before = session.selection
        if direction == .backward { textView.moveUp(nil) } else { textView.moveDown(nil) }
        return session.selection != before
    }

    /// Shows words at the cursor while they are being spoken, or takes them away with `nil`. The
    /// document does not change.
    public func showSpeech(_ text: String?) { textView.showSpeech(text) }

    // The clipboard, for controls outside the text view, which select whole words. Each returns `false` if there is nothing to do.

    public func copySelection() -> Bool {
        textView.copySelection(to: .general, byWord: true)
    }

    public func cutSelection() -> Bool {
        textView.cutSelection(to: .general, byWord: true)
    }

    public func paste(withFormatting: Bool) -> Bool {
        let types = withFormatting ? textView.readablePasteboardTypes : [.string]
        guard NSPasteboard.general.availableType(from: types) != nil else { return false }
        if withFormatting { textView.paste(nil) } else { textView.pasteWithoutFormatting(nil) }
        return true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func loadView() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 820, height: 620))
        scrollView.hasVerticalScroller = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Self.zoomLevels.first!
        scrollView.maxMagnification = Self.zoomLevels.last!
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        scrollView.documentView = textView
        view = scrollView
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(textView)
    }

    // MARK: Zoom

    static let zoomLevels: [CGFloat] = [0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4]
    private static let zoomSetting = "Zoom"

    /// How large the document looks. This never changes the document itself.
    var zoom: CGFloat {
        get { (view as? NSScrollView)?.magnification ?? 1 }
        set {
            (view as? NSScrollView)?.magnification = newValue
            textView.scrollRangeToVisible(textView.selectedRange())
            EditorTextView.settings.set(Double(newValue), forKey: Self.zoomSetting)
        }
    }

    @objc func zoomIn(_ sender: Any?) { zoom = Self.zoomLevels.first { $0 > zoom + 0.01 } ?? zoom }
    @objc func zoomOut(_ sender: Any?) { zoom = Self.zoomLevels.last { $0 < zoom - 0.01 } ?? zoom }
    @objc func zoomToActualSize(_ sender: Any?) { zoom = 1 }

    /// New windows open at the size that was used last.
    public override func viewWillAppear() {
        super.viewWillAppear()
        let saved = EditorTextView.settings.double(forKey: Self.zoomSetting)
        if saved > 0, zoom == 1 { (view as? NSScrollView)?.magnification = saved }
    }

    // MARK: Commands

    /// Runs the command carried by a menu or toolbar item.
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
        case #selector(evenOutColumns(_:)), #selector(chooseRowHeight(_:)): return session.selectedCells != nil
        default: break
        }
        guard let box = menuItem.representedObject as? CommandBox else { return true }
        menuItem.state = session.isActive(box.command) ? .on : .off
        return session.canPerform(box.command)
    }

    @objc func chooseLetterSpacing(_ sender: Any?) {
        askForNumber(
            "Letter Spacing", "Extra space between letters, in points. Use a negative number to bring letters closer together.",
            value: session.visibleFormat.letterSpacing ?? 0, range: -10...100
        ) { .formatText(.letterSpacing($0 == 0 ? nil : $0)) }
    }

    @objc func chooseLineSpacing(_ sender: Any?) {
        askForNumber(
            "Line Spacing", "A multiple of single spacing, such as 1.25.",
            value: selectedParagraphFormat.lineSpacing ?? ParagraphFormat.defaultLineSpacing, range: 0.5...10
        ) { .formatParagraphs(.lineSpacing($0)) }
    }

    @objc func chooseSpaceBefore(_ sender: Any?) {
        let format = selectedParagraphFormat
        askForNumber(
            "Space Before Paragraph", "In points.", value: format.spaceBefore ?? format.style.spacing.before, range: 0...500
        ) { .formatParagraphs(.spaceBefore($0)) }
    }

    @objc func chooseSpaceAfter(_ sender: Any?) {
        let format = selectedParagraphFormat
        askForNumber(
            "Space After Paragraph", "In points.", value: format.spaceAfter ?? format.style.spacing.after, range: 0...500
        ) { .formatParagraphs(.spaceAfter($0)) }
    }

    @objc func editLink(_ sender: Any?) {
        guard let window = view.window else { return }
        let session = session
        let outline = session.document.outline
        let current = session.selectedLink
        let address = NSTextField(string: current.map { $0.hasPrefix("#") ? "" : $0 } ?? "")
        address.placeholderString = "example.com or name@example.com"
        address.setAccessibilityLabel("Web or email address")
        let heading = NSPopUpButton()
        heading.setAccessibilityLabel("Heading in this document")
        heading.addItem(withTitle: "None")
        // Built one at a time, because a popup button drops repeated titles.
        for item in outline { heading.menu?.addItem(NSMenuItem(title: item.title, action: nil, keyEquivalent: "")) }
        if let current, let position = session.document.position(ofLink: current),
           let index = outline.firstIndex(where: { $0.position == position }) { heading.selectItem(at: index + 1) }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Address:"), address], [NSTextField(labelWithString: "Or heading:"), heading],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        address.widthAnchor.constraint(equalToConstant: 260).isActive = true
        heading.widthAnchor.constraint(equalToConstant: 260).isActive = true
        grid.frame.size = grid.fittingSize
        let alert = NSAlert()
        alert.messageText = current == nil ? "Add Link" : "Edit Link"
        alert.informativeText = "Link to a web page, an email address, or a heading in this document."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        if current != nil { alert.addButton(withTitle: "Remove Link") }
        alert.window.initialFirstResponder = address
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn:
                let isDone = if !address.stringValue.isEmpty {
                    session.perform(.setLink(address.stringValue))
                } else if heading.indexOfSelectedItem > 0 {
                    session.perform(.linkToHeading(at: outline[heading.indexOfSelectedItem - 1].position))
                } else {
                    false
                }
                if !isDone { NSSound.beep() }
            case .alertThirdButtonReturn: session.perform(.setLink(nil))
            default: break
            }
        }
    }

    @objc func showWordCount(_ sender: Any?) {
        guard let window = view.window else { return }
        session.endTyping()
        func summary(_ title: String, _ text: String) -> String {
            let count = TextStatistics(text)
            return """
            \(title)
            Words: \(count.words.formatted())
            Characters: \(count.characters.formatted())
            Characters without spaces: \(count.charactersWithoutSpaces.formatted())
            Paragraphs: \(count.paragraphs.formatted())
            """
        }
        let alert = NSAlert()
        alert.messageText = "Word Count"
        let document = summary("Document", session.document.text)
        alert.informativeText = session.selection.isEmpty ? document : summary("Selection", session.selectedText) + "\n\n" + document
        alert.beginSheetModal(for: window)
    }

    @objc func evenOutColumns(_ sender: Any?) {
        guard let cells = session.selectedCells, let table = session.document.table(at: cells.block) else { return }
        session.perform(.setTableColumnWidths(Array(repeating: 1, count: table.columnCount)))
    }

    @objc func chooseRowHeight(_ sender: Any?) {
        guard let cells = session.selectedCells, let table = session.document.table(at: cells.block) else { return }
        askForNumber(
            "Row Height", "The smallest height, in points. Use 0 to fit the text.",
            value: table.rowHeights[cells.rows.lowerBound], range: 0...2000
        ) { .setTableRowHeight($0) }
    }

    @objc func chooseTableSize(_ sender: Any?) {
        guard let window = view.window else { return }
        let fields = ["Rows", "Columns"].map { label in
            let field = NSTextField(string: "3")
            field.setAccessibilityLabel(label)
            field.widthAnchor.constraint(equalToConstant: 60).isActive = true
            return field
        }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Rows:"), fields[0]], [NSTextField(labelWithString: "Columns:"), fields[1]],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.frame.size = grid.fittingSize
        let alert = NSAlert()
        alert.messageText = "Insert Table"
        alert.informativeText = "A new table can have up to \(Table.maximumInsertSize) rows and columns. You can add more later."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Insert")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = fields[0]
        fields[0].nextKeyView = fields[1]
        alert.beginSheetModal(for: window) { [session] response in
            guard response == .alertFirstButtonReturn else { return }
            guard let rows = Int(fields[0].stringValue), let columns = Int(fields[1].stringValue), rows > 0, columns > 0 else {
                return NSSound.beep()
            }
            session.perform(.insertTable(rows: rows, columns: columns))
        }
    }

    private var selectedParagraphFormat: ParagraphFormat { session.selectedParagraphs[0].paragraph.format }

    /// Asks for a number in a sheet, then runs a command with it.
    private func askForNumber(
        _ title: String, _ explanation: String, value: Double, range: ClosedRange<Double>,
        command: @escaping (Double) -> EditorCommand
    ) {
        guard let window = view.window else { return }
        let field = NSTextField(string: value.formatted())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 22)
        field.setAccessibilityLabel(title)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = explanation
        alert.accessoryView = field
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [session] response in
            guard response == .alertFirstButtonReturn else { return }
            guard let number = try? Double(field.stringValue, format: .number) else { return NSSound.beep() }
            session.perform(command(min(max(number, range.lowerBound), range.upperBound)))
        }
    }

    /// Puts the cursor back in the text, such as after using a toolbar control.
    func focusText() {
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
        let changed = storage.update(NSRange(location: start, length: end - start), to: text)
        storage.endEditing()
        textView.isApplyingChange = false
        shown = new
        showSelection()
        textView.didChangeText()
        if let changed, !checkingEverything { textView.recheckSpelling(around: changed) }
    }

    private func showSelection() {
        let item = session.selectedParagraphs[0]
        let range = NSRange(session.selection)
        let isLast = item.end == session.document.length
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
        let attributes = renderer.typingAttributes(session.directFormat, in: item.paragraph.format, cell: cell, marker: nil)
        textView.typingAttributes = attributes
        if let font = attributes[.font] as? NSFont, viewIfLoaded?.window?.isMainWindow == true {
            NSFontManager.shared.setSelectedFont(font, isMultiple: false)
        }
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
        let attributes = renderer.typingAttributes(TextFormat(), in: last.format, cell: nil, marker: shown.last?.markers.last ?? nil)
        layoutManager.lastLineMarker = attributes[.listMarker] as? MarkerBox
        layoutManager.lastLineFont = (typed ?? attributes)[.font] as? NSFont
        layoutManager.lastLineAttributes = typed == nil ? attributes.filter { $0.key != .listMarker } : nil
    }
}

private extension NSTextStorage {
    /// Changes a range to match new text while touching as few characters as possible, so that
    /// layout, scrolling, and spelling marks elsewhere are left alone. Returns where characters
    /// changed, or `nil` if only their looks did.
    func update(_ range: NSRange, to new: NSAttributedString) -> NSRange? {
        let old = Array((string as NSString).substring(with: range).utf16), text = Array(new.string.utf16)
        let prefix = zip(old, text).prefix { $0 == $1 }.count
        let suffix = min(zip(old.reversed(), text.reversed()).prefix { $0 == $1 }.count, min(old.count, text.count) - prefix)
        let isChanged = prefix + suffix < max(old.count, text.count)
        if isChanged {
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
        return isChanged ? NSRange(location: range.location + prefix, length: text.count - prefix - suffix) : nil
    }
}
