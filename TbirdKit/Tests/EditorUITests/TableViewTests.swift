import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
private func tableEditor() throws -> (EditorSession, EditorViewController, EditorTextView) {
    let session = EditorSession(document: RichDocument(text: "above"))
    session.perform(.select(5..<5))
    session.perform(.insertTable(rows: 2, columns: 2))
    for text in ["a", "b", "c", "d"] {
        session.perform(.insertText(text))
        if text != "d" { session.perform(.moveToCell(.forward)) }
    }
    let controller = EditorViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    window.setContentSize(NSSize(width: 648, height: 500))
    window.layoutIfNeeded()
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
    return (session, controller, view)
}

/// Scans across the first row and down the first column.
@MainActor
private func edges(_ view: EditorTextView) throws -> [EditorTextView.TableEdge.Kind: EditorTextView.TableEdge] {
    let down = stride(from: 0.0, to: 480, by: 2).lazy.compactMap { view.tableEdge(at: NSPoint(x: 60, y: $0)) }
    let row = try #require(down.first { $0.kind == .row })
    let across = stride(from: 0.0, to: 648, by: 2).lazy.compactMap { view.tableEdge(at: NSPoint(x: $0, y: row.cell.midY)) }
    return [.row: row, .column: try #require(across.first { $0.kind == .column })]
}

@MainActor
@Test func draggingAColumnEdgeResizesColumns() throws {
    let (session, controller, view) = try tableEditor()
    let edge = try #require(try edges(view)[.column])
    #expect(edge.column == 0)
    view.resize(edge, by: 60)
    let widths = try #require(session.document.table(at: 1)).columnWidths
    #expect(abs(widths[0] - 0.6) < 0.02)
    #expect(abs(widths[0] + widths[1] - 1) < 0.0001)
    withExtendedLifetime(controller) {}
}

@MainActor
@Test func draggingARowEdgeResizesTheRow() throws {
    let (session, controller, view) = try tableEditor()
    let edge = try #require(try edges(view)[.row])
    #expect(edge.row == 0)
    view.resize(edge, by: 40)
    view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
    let after = try #require(try edges(view)[.row])
    #expect(abs(after.cell.height - edge.cell.height - 40) < 3)
    #expect(session.document.table(at: 1)?.rowHeights[1] == 0)

    // Longer text still makes the row taller than its set height.
    session.perform(.insertText("1\n2\n3\n4\n5\n6\n7\n8"))
    view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
    #expect(try #require(try edges(view)[.row]).cell.height > after.cell.height + 30)
    withExtendedLifetime(controller) {}
}

@MainActor
private func longTable() throws -> (EditorSession, EditorViewController, EditorTextView) {
    // The first cell of every seventh row is short beside a tall one, so its text is far from the bottom of the row.
    let rows = (0..<60).map { row in
        (0..<3).map { column in
            var format = CellFormat()
            if (row + column) % 4 == 0 { format.background = DocumentColor(red: 1, green: 0.9, blue: 0.6) }
            if row % 5 == 0 { format.borderWidth = 3 }
            let lines = row % 7 == 3 && column == 2 ? 12 : 1
            return Cell((0..<lines).map { Paragraph("Row \(row) column \(column) line \($0)") }, format: format)
        }
    }
    let session = EditorSession(document: RichDocument([.paragraph(Paragraph("above")), .table(Table(cells: rows)), .paragraph(Paragraph("below"))]))
    let controller = EditorViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    window.setContentSize(NSSize(width: 648, height: 500))
    window.layoutIfNeeded()
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
    return (session, controller, view)
}

/// Whatever is left out while a part of a table is drawn must not be missing. Scrolling slowly draws thin parts, and some of
/// those have no text.
@MainActor
@Test(arguments: [(2, 5), (9, 31), (90, 61)]) func aPartOfATableLooksLikeThatPartOfAllOfIt(partHeight: Int, step: Int) throws {
    let (session, controller, view) = try longTable()
    session.perform(.select(40..<900))
    func draw(_ rect: NSRect) throws -> NSBitmapImageRep {
        let picture = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(rect.width), pixelsHigh: Int(rect.height), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        view.cacheDisplay(in: rect, to: picture)
        return picture
    }
    let height = view.bounds.height.rounded(.down), all = try draw(NSRect(x: 0, y: 0, width: 640, height: height))
    let rowLength = all.bytesPerRow, whole = try #require(all.bitmapData)
    #expect(Set(UnsafeBufferPointer(start: whole, count: rowLength * Int(height))).count > 10, "There has to be something to compare")
    for y in stride(from: 0, to: Int(height) - partHeight, by: step) {
        let part = try draw(NSRect(x: 0, y: y, width: 640, height: partHeight))
        #expect(part.bytesPerRow == rowLength)
        #expect(memcmp(part.bitmapData, whole + y * rowLength, rowLength * partHeight) == 0, "At \(y)")
    }
    withExtendedLifetime(controller) {}
}

@MainActor
@Test func cellsAreFoundAnywhereInALongTable() throws {
    let (session, controller, view) = try longTable()
    let manager = try #require(view.layoutManager as? EditorLayoutManager), origin = view.textContainerOrigin
    var found: Set<Int> = []
    for y in stride(from: 0, to: view.bounds.height, by: 7) {
        let point = NSPoint(x: 40, y: y - origin.y)
        guard let row = manager.tableRow(at: point) else { continue }
        #expect(row.cells.count == 3 && row.rect.minY <= point.y && point.y < row.rect.maxY)
        guard case .cell(_, let index, 0, 0) = session.document.paragraph(at: row.characters.location).location else {
            Issue.record("Rows start with their first cell")
            return
        }
        found.insert(index)
    }
    #expect(found == Set(0..<60))
    withExtendedLifetime(controller) {}
}

/// With a new table on screen for every key, long tables would be slow to type in.
@MainActor
@Test func typingInACellLeavesTheTableAlone() throws {
    let (session, controller, view) = try longTable()
    func table(at position: Int) -> NSTextTable? {
        let style = view.storage.attribute(.paragraphStyle, at: position, effectiveRange: nil) as? NSParagraphStyle
        return (style?.textBlocks.first as? NSTextTableBlock)?.table
    }
    let before = try #require(table(at: 6)), middle = session.document.paragraphs(ofBlock: 1).dropFirst(100).first!
    session.perform(.select(middle.end..<middle.end))
    session.perform(.insertText("more\nlines"))
    session.perform(.toggleList(.numbered))
    session.perform(.toggle(.bold))
    session.perform(.insertText("!"))
    #expect(table(at: 6) === before && table(at: middle.start) === before && table(at: session.document.length - 6) === before)
    #expect(view.string == session.document.text)
    withExtendedLifetime(controller) {}
}

/// Speech and AI apps can change the document before the mouse button is released.
@MainActor
@Test func resizingFollowsATableThatMoves() throws {
    let (session, controller, view) = try tableEditor()
    let edge = try #require(try edges(view)[.column])
    view.press = .init(position: edge.position)
    session.perform(.replaceBlocks([BlockReplacement(0..<0, with: [.paragraph(Paragraph("A new first line")), .table(Table(cells: [[Cell([Paragraph("x")])]]))])]))
    view.resize(edge, at: view.press?.position, by: 60)
    #expect(abs(try #require(session.document.table(at: 3)).columnWidths[0] - 0.6) < 0.02)

    // The column, and then the table, is gone.
    for blocks in [[Block.table(Table(cells: [[Cell([Paragraph("a")])]]))], []] {
        session.perform(.replaceBlocks([BlockReplacement(3..<session.document.blocks.count, with: blocks)]))
        let before = session.document
        view.resize(edge, at: view.press?.position, by: 60)
        #expect(session.document == before)
    }
    withExtendedLifetime(controller) {}
}
