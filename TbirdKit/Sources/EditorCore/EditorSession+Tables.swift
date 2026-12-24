import Foundation

/// Commands for tables.
extension EditorSession {
    func insertTable(rows: Int, columns: Int) {
        let limit = 1...Table.maximumInsertSize
        let table = Table(rows: min(max(rows, limit.lowerBound), limit.upperBound), columns: min(max(columns, limit.lowerBound), limit.upperBound))
        let selection = selection
        commit(named: "Insert Table") { document, cursor in
            document.replace(selection, with: [.table(table)])
            let first = document.paragraphs.first { $0.location.isInTable && $0.start >= selection.lowerBound }
            cursor = Range(at: first?.start ?? selection.lowerBound)
        }
    }

    func editTable(_ command: EditorCommand) {
        guard let cells = selectedCells, let table = document.table(at: cells.block) else { return }
        let start = document.paragraphs.first { $0.location.block == cells.block }!.start
        if command == .deleteTable
            || command == .deleteTableRows && cells.rows.count == table.rows.count
            || command == .deleteTableColumns && cells.columns.count == table.columnCount {
            commit(named: command.title) { document, cursor in
                document.removeBlock(at: cells.block)
                cursor = Range(at: min(start, document.length))
            }
            return
        }
        var target: (row: Int, column: Int)?
        commit(named: command.title) { document, cursor in
            document.updateTable(at: cells.block) { table in
                switch command {
                case .insertTableRow(let edge):
                    let source = edge == .before ? cells.rows.lowerBound : cells.rows.upperBound
                    let index = edge == .before ? source : source + 1
                    table.insertRow(at: index, copying: source)
                    target = (index, edge == .after && cells.columns.upperBound == table.columnCount - 1 ? 0 : cells.columns.lowerBound)
                case .insertTableColumn(let edge):
                    let source = edge == .before ? cells.columns.lowerBound : cells.columns.upperBound
                    let index = edge == .before ? source : source + 1
                    table.insertColumn(at: index, copying: source)
                    target = (cells.rows.lowerBound, index)
                case .deleteTableRows:
                    table.removeRows(cells.rows)
                    target = (min(cells.rows.lowerBound, table.rows.count - 1), cells.columns.lowerBound)
                case .deleteTableColumns:
                    table.removeColumns(cells.columns)
                    target = (cells.rows.lowerBound, min(cells.columns.lowerBound, table.columnCount - 1))
                case .setTableColumnWidths(let widths): table.setColumnWidths(widths)
                case .setTableRowHeight(let height):
                    for row in cells.rows { table.setRowHeight(height, row: row) }
                case .formatCells(let change):
                    for row in cells.rows { for column in cells.columns { change.apply(to: &table.rows[row][column].format) } }
                default: break
                }
            }
            if let target, let item = document.paragraphs.first(where: {
                $0.location == .cell(block: cells.block, row: target.row, column: target.column, index: 0)
            }) {
                cursor = Range(at: item.start)
            }
        }
    }

    func moveToCell(_ direction: Direction) {
        guard let cells = selectedCells, let table = document.table(at: cells.block) else { return }
        let step = direction == .forward ? 1 : -1
        let index = cells.rows.lowerBound * table.columnCount + cells.columns.lowerBound + step
        if index < 0 { return }
        if index >= table.rows.count * table.columnCount {
            // Like other word processors, moving past the last cell adds a row.
            perform(.insertTableRow(.after))
            return
        }
        selectCell(block: cells.block, row: index / table.columnCount, column: index % table.columnCount)
    }

    private func selectCell(block: Int, row: Int, column: Int) {
        let inside = document.paragraphs.filter {
            if case .cell(block, row, column, _) = $0.location { true } else { false }
        }
        if let first = inside.first, let last = inside.last { select(first.start..<last.end) }
    }
}
