import AppKit
import EditorCore

/// Checkboxes, table edges, and the contextual menu.
extension EditorTextView {
    // MARK: Pressing the mouse button

    /// Where a drag began. Until the button is released, speech and AI apps can still change the text.
    struct MousePress {
        /// In the text on screen. It moves along when text before it changes.
        var position: Int
        /// The text has changed since.
        var isOutdated = false
    }

    override func mouseDown(with event: NSEvent) {
        showSpeech(nil)
        let point = convert(event.locationInWindow, from: nil)
        if let edge = tableEdge(at: point) {
            press = MousePress(position: edge.position)
            resize(edge, from: event)
        } else if let position = checkbox(at: point) {
            session.perform(.select(position..<position))
            session.perform(.toggleChecked)
        } else {
            press = MousePress(position: dragStart(for: event, at: characterIndexForInsertion(at: point)))
            super.mouseDown(with: event)
        }
        press = nil
    }

    /// With Shift, a click moves the closer end of the selection, and the other one stays.
    private func dragStart(for event: NSEvent, at position: Int) -> Int {
        guard event.modifierFlags.contains(.shift) else { return position }
        let selected = selectedRange()
        return position - selected.location < NSMaxRange(selected) - position ? NSMaxRange(selected) : selected.location
    }

    /// The system only knows how many characters into the old text a drag began. Once the text changes, that is
    /// another place, or even past the end.
    override func selectionRange(forProposedRange proposed: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        guard let press, press.isOutdated, let window else { return super.selectionRange(forProposedRange: proposed, granularity: granularity) }
        // Other events, such as those for scrolling at the edge, have no place.
        let event = NSApp.currentEvent.flatMap { [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains($0.type) ? $0 : nil }
        let mouse = characterIndexForInsertion(at: convert(event?.locationInWindow ?? window.mouseLocationOutsideOfEventStream, from: nil))
        let range = min(press.position, mouse)..<max(press.position, mouse)
        return super.selectionRange(forProposedRange: NSRange(range), granularity: granularity)
    }

    // MARK: Checkboxes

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
        // Vertical text would only turn the window's view of it. A document cannot say so.
        menu?.items.removeAll { $0.submenu?.items.contains { $0.action == #selector(changeLayoutOrientation(_:)) } == true }
        guard isEditable, session.selectedCells != nil, let menu, !menu.items.contains(where: { $0.title == "Table" }) else { return menu }
        let item = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
        item.submenu = CommandMenus.table().menu()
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
        guard isEditable else { return nil }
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
        // Unfinished text is only on screen, so positions there do not match the document.
        guard !isComposing, let layoutManager = layoutManager as? EditorLayoutManager else { return nil }
        let origin = textContainerOrigin, inside = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let cell = layoutManager.tableRow(at: inside)?.cells.first(where: { $0.rect.contains(inside) }) else { return nil }
        let item = session.document.paragraph(at: cell.characters.location)
        guard case .cell(_, let row, let column, _) = item.location else { return nil }
        return (cell.rect.offsetBy(dx: origin.x, dy: origin.y), item, row, column)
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
        if abs(distance) >= 1 { resize(edge, at: press?.position, by: distance) }
    }

    /// `position` is where the start of the cell before the edge is by now.
    func resize(_ edge: TableEdge, at position: Int? = nil, by distance: CGFloat) {
        let position = position ?? edge.position
        // The table, or its column, can be gone by now.
        guard case .cell(let block, let row, edge.column, _) = session.document.paragraph(at: position).location,
              let table = session.document.table(at: block), edge.kind == .row || edge.column < table.columnCount - 1 else { return }
        session.perform(.select(position..<position))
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
            let format = table.rows[row][edge.column].format
            let content = edge.cell.height + distance - 2 * (format.padding + format.borderWidth)
            session.perform(.setTableRowHeight(max(content, 0)))
        }
    }

    // MARK: Finding checkboxes

    /// The start of the checklist item whose checkbox is at a point.
    private func checkbox(at point: NSPoint) -> Int? {
        guard isEditable, !isComposing, let layoutManager = layoutManager as? EditorLayoutManager else { return nil }
        let position = characterIndexForInsertion(at: point)
        let item = session.document.paragraphs(touching: position..<position)[0]
        guard item.paragraph.format.list?.kind == .checklist, let rect = layoutManager.markerRect(forParagraphAt: item.start) else { return nil }
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).contains(point) ? item.start : nil
    }
}
