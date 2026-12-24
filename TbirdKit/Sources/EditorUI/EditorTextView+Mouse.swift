import AppKit
import EditorCore

/// Checkboxes, table edges, and the contextual menu.
extension EditorTextView {
    // MARK: Checkboxes

    override func mouseDown(with event: NSEvent) {
        showSpeech(nil)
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
        // Unfinished text is only on screen, so positions there do not match the document.
        guard !isComposing, let layoutManager, let textContainer, storage.length > 0 else { return nil }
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
        guard !isComposing, let layoutManager = layoutManager as? EditorLayoutManager else { return nil }
        let position = characterIndexForInsertion(at: point)
        let item = session.document.paragraphs(touching: position..<position)[0]
        guard item.paragraph.format.list?.kind == .checklist, let rect = layoutManager.markerRect(forParagraphAt: item.start) else { return nil }
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).contains(point) ? item.start : nil
    }
}
