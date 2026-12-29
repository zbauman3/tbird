import AppKit

/// The rows of a table on screen. For a table, the system always thinks of all of it, which is slow in a long one.
/// This finds a row by going up or down from the nearest one.
///
/// Every place is in the coordinates of the text container.
extension EditorLayoutManager {
    struct TableRow {
        /// At least one, from left to right.
        fileprivate(set) var cells: [(characters: NSRange, rect: NSRect)] = []
        fileprivate let table: NSTextTable

        var characters: NSRange { cells[0].characters.union(cells[cells.count - 1].characters) }
        var rect: NSRect { cells.reduce(.null) { $0.union($1.rect) } }
    }

    /// The table row beside or behind a point, or `nil` if there is none at that height.
    func tableRow(at point: NSPoint) -> TableRow? {
        guard let container = textContainers.first, let length = textStorage?.length, length > 0 else { return nil }
        let nearest = characterIndexForGlyph(at: glyphIndex(for: point, in: container))
        // The nearest character can be in a row above or below, when that one's text is closer.
        var row = tableRow(at: min(nearest, length - 1)), step = 0
        while let current = row {
            let rect = current.rect, next = point.y < rect.minY ? -1 : point.y >= rect.maxY ? 1 : 0
            if next == 0 { return current }
            // Between two rows.
            if next == -step { return nil }
            step = next
            row = tableRow(beside: current, step)
        }
        return nil
    }

    /// Leaves out the rows of long tables that are not being drawn right now.
    func withoutHiddenRows(_ glyphs: NSRange, drawnAt origin: NSPoint) -> NSRange {
        guard let clip = NSGraphicsContext.current?.cgContext.boundingBoxOfClipPath, !clip.isEmpty, !clip.isInfinite else { return glyphs }
        // Rows share their borders, so the ones next to what is drawn count, too.
        func edge(_ y: CGFloat, _ step: Int) -> NSRange? {
            guard let row = tableRow(at: NSPoint(x: clip.midX - origin.x, y: y - origin.y)) else { return nil }
            return glyphRange(forCharacterRange: (tableRow(beside: row, step) ?? row).characters, actualCharacterRange: nil)
        }
        let start = max(edge(clip.minY, -1)?.location ?? 0, glyphs.location)
        let end = min(edge(clip.maxY, 1).map { NSMaxRange($0) } ?? .max, NSMaxRange(glyphs))
        return start < end ? NSRange(location: start, length: end - start) : glyphs
    }

    private static let widestBorder: CGFloat = 10

    /// The glyphs of the whole table rows at the edges of a part and between them, or `nil` if there are none.
    func glyphsOfTableRows(in part: NSRect) -> NSRange? {
        // Half of a border is outside of its row.
        let rows = [part.minY - Self.widestBorder, part.midY, part.maxY + Self.widestBorder].compactMap { tableRow(at: NSPoint(x: part.midX, y: $0)) }
        guard let first = rows.first, let last = rows.last else { return nil }
        return glyphRange(forCharacterRange: first.characters.union(last.characters), actualCharacterRange: nil)
    }

    /// The row above or below in the same table.
    private func tableRow(beside row: TableRow, _ step: Int) -> TableRow? {
        let position = step < 0 ? row.characters.location - 1 : NSMaxRange(row.characters)
        guard position >= 0, position < textStorage?.length ?? 0, let found = tableRow(at: position), found.table === row.table else { return nil }
        return found
    }

    private func tableRow(at character: Int) -> TableRow? {
        guard let storage = textStorage, let block = storage.tableCell(at: character) else { return nil }
        func isInRow(_ position: Int) -> Bool {
            guard position >= 0, position < storage.length, let other = storage.tableCell(at: position) else { return false }
            return other.table === block.table && other.startingRow == block.startingRow
        }
        var start = character
        repeat { start = storage.range(of: storage.tableCell(at: start)!, at: start).location - 1 } while isInRow(start)
        var row = TableRow(table: block.table), position = start + 1
        repeat {
            let cell = storage.tableCell(at: position)!, characters = storage.range(of: cell, at: position)
            row.cells.append((characters, boundsRect(for: cell, glyphRange: glyphRange(forCharacterRange: characters, actualCharacterRange: nil))))
            position = NSMaxRange(characters)
        } while isInRow(position)
        return row
    }
}

private extension NSTextStorage {
    func tableCell(at position: Int) -> NSTextTableBlock? {
        (attribute(.paragraphStyle, at: position, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock
    }
}
