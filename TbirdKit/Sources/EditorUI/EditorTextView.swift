import AppKit
import EditorCore

/// A text view that never changes its own text. Every edit becomes an `EditorCommand`.
///
/// The one exception is text still being composed, such as an accent or Japanese input. It stays
/// in the view until it is finished, and then it is sent as a command.
final class EditorTextView: NSTextView {
    static let maximumTextWidth: CGFloat = 720

    let session: EditorSession
    /// Called to draw the document again after unfinished text is taken out.
    var restoreText: () -> Void = {}
    private(set) var isComposing = false
    private var isUnmarking = false
    var isApplyingChange = false

    init(session: EditorSession) {
        self.session = session
        let storage = NSTextStorage()
        let layoutManager = EditorLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        self.storage = storage
        super.init(frame: .zero, textContainer: container)
        allowsUndo = false
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        isRichText = true
        usesFontPanel = false
        // Only the background changes, so selected text still shows its own color.
        selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        usesRuler = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = NSSize(width: 24, height: 24)
    }

    /// Keeps the storage alive, because a layout manager does not own it.
    private let storage: NSTextStorage

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Keeps lines at a comfortable length in wide windows.
    override func setFrameSize(_ newSize: NSSize) {
        let inset = max(24, (newSize.width - Self.maximumTextWidth) / 2)
        if inset != textContainerInset.width { textContainerInset = NSSize(width: inset, height: 24) }
        super.setFrameSize(newSize)
    }

    // MARK: Selection

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !isApplyingChange, !isComposing else { return }
        let selected = selectedRanges.map(\.rangeValue)
        let start = selected.map(\.location).min() ?? 0
        let end = selected.map { NSMaxRange($0) }.max() ?? 0
        session.perform(.select(start..<end))
    }

    // MARK: Editing

    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        if isComposing { return true }
        guard !isApplyingChange, let replacementStrings else { return false }
        // Replacing every match at once is a single undo step.
        session.undoManager.beginUndoGrouping()
        defer { session.undoManager.endUndoGrouping() }
        // Work from the end so earlier ranges stay correct.
        for (range, text) in zip(affectedRanges.map(\.rangeValue), replacementStrings).reversed() {
            let range = range.location..<NSMaxRange(range)
            if range != session.selection {
                session.perform(.replaceText(range, with: text))
            } else if text.isEmpty {
                if !range.isEmpty { session.perform(.delete(.backward, .character)) }
            } else {
                session.perform(.insertText(text))
            }
        }
        return false
    }

    override func insertNewline(_ sender: Any?) { session.perform(.insertParagraph) }
    override func insertLineBreak(_ sender: Any?) { session.perform(.insertParagraph) }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { session.perform(.insertParagraph) }
    override func deleteBackward(_ sender: Any?) { session.perform(.delete(.backward, .character)) }
    override func deleteForward(_ sender: Any?) { session.perform(.delete(.forward, .character)) }

    override func insertTab(_ sender: Any?) {
        if session.perform(.moveToCell(.forward)) { return }
        if isAtListItemStart { session.perform(.formatParagraphs(.indent(by: 1))) } else { session.perform(.insertText("\t")) }
    }

    override func insertBacktab(_ sender: Any?) {
        if session.perform(.moveToCell(.backward)) { return }
        session.perform(.formatParagraphs(.indent(by: -1)))
    }

    private var isAtListItemStart: Bool {
        let paragraphs = session.selectedParagraphs
        return paragraphs[0].paragraph.format.list != nil
            && (paragraphs.count > 1 || session.selection.lowerBound == paragraphs[0].start)
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        let address = (link as? URL)?.absoluteString ?? link as? String ?? ""
        if let position = session.document.position(ofLink: address) {
            session.perform(.select(position..<position))
        } else if LinkAddress.completed(address) == address, !address.hasPrefix("#") {
            super.clicked(onLink: link, at: charIndex)
        } else {
            NSSound.beep()
        }
    }

    // MARK: Font and color panels

    override func changeFont(_ sender: Any?) {
        guard let manager = sender as? NSFontManager, let old = typingAttributes[.font] as? NSFont else { return }
        let new = manager.convert(old)
        let traits = new.fontDescriptor.symbolicTraits
        if new.familyName != old.familyName { session.perform(.formatText(.fontName(new.familyName))) }
        if new.pointSize != old.pointSize { session.perform(.formatText(.fontSize(new.pointSize))) }
        if traits.contains(.bold) != session.isOn(.bold) { session.perform(.toggle(.bold)) }
        if traits.contains(.italic) != session.isOn(.italic) { session.perform(.toggle(.italic)) }
    }

    override func changeColor(_ sender: Any?) {
        guard let color = (sender as? NSColorPanel)?.color.usingColorSpace(.sRGB) else { return }
        session.perform(.formatText(.color(DocumentColor(
            red: color.redComponent, green: color.greenComponent, blue: color.blueComponent
        ))))
    }

    override func changeAttributes(_ sender: Any?) {}

    // MARK: Clipboard and dragging

    private static let contentType = NSPasteboard.PasteboardType("com.zbauman3.tbird.content")

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.contentType, .rtf, .string]
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.contentType, .string]
    }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == .string { return pasteboard.setString(session.selectedText, forType: .string) }
        guard type == Self.contentType else { return super.writeSelection(to: pasteboard, type: type) }
        guard let data = try? DocumentFile.data(for: session.document.content(in: session.selection)) else { return false }
        return pasteboard.setData(data, forType: type)
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == Self.contentType {
            guard let data = pasteboard.data(forType: type), let content = try? DocumentFile.document(from: data) else { return false }
            return session.perform(.insertContent(content))
        }
        guard let text = pasteboard.string(forType: .string) else { return false }
        return session.perform(.insertText(text))
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard sender.draggingSource as? NSTextView === self, sender.draggingSourceOperationMask.contains(.move) else {
            return super.performDragOperation(sender)
        }
        // Moving text inside one document is a single step, so one undo puts it back.
        let target = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        session.perform(.moveSelection(to: target))
        return true
    }

    // MARK: Composing

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        isComposing = true
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        if !hasMarkedText(), !isUnmarking {
            isComposing = false
            restoreText()
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if isComposing, !isUnmarking {
            finishComposing(with: (string as? NSAttributedString)?.string ?? string as? String ?? "")
        } else {
            super.insertText(string, replacementRange: replacementRange)
        }
    }

    override func unmarkText() {
        guard isComposing, !isUnmarking else { return super.unmarkText() }
        let marked = markedRange()
        finishComposing(with: marked.length > 0 ? (self.string as NSString).substring(with: marked) : "")
    }

    private func finishComposing(with text: String) {
        // The system inserts the unfinished text from inside this call. Let it, so that it stops
        // treating the text as unfinished, and then put the document's own text back.
        isUnmarking = true
        super.unmarkText()
        isUnmarking = false
        isComposing = false
        restoreText()
        if !text.isEmpty { session.perform(.insertText(text)) }
    }

    // MARK: Checkboxes

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let edge = tableEdge(at: point) {
            resize(edge, from: event)
        } else if let position = checkbox(at: point) {
            session.perform(.select(position..<position))
            session.perform(.toggleChecked)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        switch tableEdge(at: convert(event.locationInWindow, from: nil))?.kind {
        case .column: NSCursor.columnResize.set()
        case .row: NSCursor.rowResize.set()
        case nil: super.mouseMoved(with: event)
        }
    }

    /// Adds the table commands to the usual menu when the click is inside a table.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        guard session.selectedCells != nil, let menu, !menu.items.contains(where: { $0.title == "Table" }) else { return menu }
        let item = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
        item.submenu = CommandMenus.table()
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    // MARK: Resizing tables

    struct TableEdge {
        enum Kind { case row, column }
        let kind: Kind
        /// The start of a paragraph in the cell before the edge.
        let position: Int
        let row: Int
        let column: Int
        /// The cell before the edge, in view coordinates.
        let cell: NSRect
    }

    /// The edge between two columns, or below a row, that is close enough to a point to drag.
    func tableEdge(at point: NSPoint) -> TableEdge? {
        let reach: CGFloat = 3
        // Look a little to each side, because an edge belongs to the cells beside it.
        for offset in [NSPoint(x: -reach, y: 0), NSPoint(x: 0, y: -reach), .zero] {
            let probe = NSPoint(x: point.x + offset.x, y: point.y + offset.y)
            guard let (rect, item, row, column) = cell(at: probe),
                  let table = session.document.table(at: item.location.block) else { continue }
            if abs(point.x - rect.maxX) <= reach, column < table.columnCount - 1 {
                return TableEdge(kind: .column, position: item.start, row: row, column: column, cell: rect)
            }
            if abs(point.y - rect.maxY) <= reach {
                return TableEdge(kind: .row, position: item.start, row: row, column: column, cell: rect)
            }
        }
        return nil
    }

    private func cell(at point: NSPoint) -> (NSRect, LocatedParagraph, row: Int, column: Int)? {
        guard let layoutManager, let textContainer, storage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let inside = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: inside, in: textContainer)
        let character = min(layoutManager.characterIndexForGlyph(at: glyph), storage.length - 1)
        let block = session.document.paragraphs(touching: character..<character)[0].location.block
        guard session.document.table(at: block) != nil else { return nil }
        // The nearest character can be in a neighboring cell, so compare the cells' own rectangles.
        for item in session.document.paragraphs {
            guard case .cell(block, let row, let column, 0) = item.location else { continue }
            let style = storage.attribute(.paragraphStyle, at: item.start, effectiveRange: nil) as? NSParagraphStyle
            guard let textBlock = style?.textBlocks.first else { continue }
            let range = layoutManager.glyphRange(
                forCharacterRange: storage.range(of: textBlock, at: item.start), actualCharacterRange: nil
            )
            let rect = layoutManager.boundsRect(for: textBlock, glyphRange: range).offsetBy(dx: origin.x, dy: origin.y)
            if rect.contains(point) { return (rect, item, row, column) }
        }
        return nil
    }

    /// Shows a line while dragging, then resizes the table once, so it is one undo step.
    private func resize(_ edge: TableEdge, from event: NSEvent) {
        guard let window else { return }
        let guide = NSBox()
        guide.boxType = .custom
        guide.borderWidth = 0
        guide.fillColor = .controlAccentColor
        addSubview(guide)
        defer { guide.removeFromSuperview() }
        var distance: CGFloat = 0
        let start = convert(event.locationInWindow, from: nil)
        var next: NSEvent? = event
        while let current = next, current.type != .leftMouseUp {
            let point = convert(current.locationInWindow, from: nil)
            switch edge.kind {
            case .column:
                distance = max(point.x - start.x, 24 - edge.cell.width)
                guide.frame = NSRect(x: edge.cell.maxX + distance - 1, y: visibleRect.minY, width: 2, height: visibleRect.height)
            case .row:
                distance = max(point.y - start.y, 12 - edge.cell.height)
                guide.frame = NSRect(x: visibleRect.minX, y: edge.cell.maxY + distance - 1, width: visibleRect.width, height: 2)
            }
            next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp])
        }
        if abs(distance) >= 1 { resize(edge, by: distance) }
    }

    func resize(_ edge: TableEdge, by distance: CGFloat) {
        session.perform(.select(edge.position..<edge.position))
        guard let cells = session.selectedCells, let table = session.document.table(at: cells.block) else { return }
        switch edge.kind {
        case .column:
            var widths = table.columnWidths
            let total = widths[edge.column] + widths[edge.column + 1]
            let change = distance / edge.cell.width * widths[edge.column]
            let smallest = min(0.04, total / 2)
            widths[edge.column] = min(max(widths[edge.column] + change, smallest), total - smallest)
            widths[edge.column + 1] = total - widths[edge.column]
            session.perform(.setTableColumnWidths(widths))
        case .row:
            let format = table.rows[edge.row][edge.column].format
            let content = edge.cell.height + distance - 2 * (format.padding + format.borderWidth)
            session.perform(.setTableRowHeight(max(content, 0)))
        }
    }

    // MARK: Finding checkboxes

    /// The start of the checklist item whose checkbox is at a point.
    private func checkbox(at point: NSPoint) -> Int? {
        guard let layoutManager = layoutManager as? EditorLayoutManager else { return nil }
        let position = characterIndexForInsertion(at: point)
        let item = session.document.paragraphs(touching: position..<position)[0]
        guard item.paragraph.format.list?.kind == .checklist, let rect = layoutManager.markerRect(forParagraphAt: item.start) else { return nil }
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).contains(point) ? item.start : nil
    }
}
