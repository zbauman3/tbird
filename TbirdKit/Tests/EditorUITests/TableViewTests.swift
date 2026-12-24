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
