public enum VerticalAlignment: String, Codable, Hashable, Sendable, CaseIterable {
    case top, middle, bottom
}

public struct CellFormat: Codable, Hashable, Sendable {
    public var background: DocumentColor?
    public var borderColor: DocumentColor?
    /// Border width in points.
    public var borderWidth: Double
    /// Space between the border and the text, in points.
    public var padding: Double
    public var verticalAlignment: VerticalAlignment

    public init() {
        borderWidth = 1
        padding = 6
        verticalAlignment = .top
    }
}

public enum CellFormatChange: Hashable, Sendable {
    case background(DocumentColor?)
    case borderColor(DocumentColor?)
    case borderWidth(Double)
    case padding(Double)
    case verticalAlignment(VerticalAlignment)

    func apply(to format: inout CellFormat) {
        switch self {
        case .background(let value): format.background = value
        case .borderColor(let value): format.borderColor = value
        case .borderWidth(let value): format.borderWidth = min(max(value, 0), 20)
        case .padding(let value): format.padding = min(max(value, 0), 72)
        case .verticalAlignment(let value): format.verticalAlignment = value
        }
    }
}

public struct Cell: Codable, Hashable, Sendable {
    /// Always holds at least one paragraph.
    public internal(set) var paragraphs: [Paragraph]
    public var format: CellFormat

    public init(_ paragraphs: [Paragraph] = [], format: CellFormat = CellFormat()) {
        self.paragraphs = paragraphs.isEmpty ? [Paragraph()] : paragraphs
        self.format = format
    }
}

/// A rectangular grid of cells. Every row has one cell for each column.
public struct Table: Codable, Hashable, Sendable {
    public static let maximumInsertSize = 20
    static let minimumColumnWidth = 0.04

    public internal(set) var rows: [[Cell]]
    /// The share of the table's width each column takes. Adds up to 1.
    public private(set) var columnWidths: [Double]
    /// The smallest height of each row in points. 0 fits the content.
    public private(set) var rowHeights: [Double]

    public var columnCount: Int { columnWidths.count }

    public init(rows: Int, columns: Int) {
        let rows = max(rows, 1), columns = max(columns, 1)
        self.rows = Array(repeating: Array(repeating: Cell(), count: columns), count: rows)
        columnWidths = Array(repeating: 1 / Double(columns), count: columns)
        rowHeights = Array(repeating: 0, count: rows)
    }

    /// Builds a table from cells, adding empty cells to short rows.
    public init(cells: [[Cell]], columnWidths: [Double]? = nil, rowHeights: [Double] = []) {
        self.init(rows: cells.count, columns: cells.map(\.count).max() ?? 1)
        for (row, values) in cells.enumerated() {
            for (column, cell) in values.enumerated() { rows[row][column] = cell }
        }
        if let columnWidths { setColumnWidths(columnWidths) }
        for (row, height) in rowHeights.enumerated() { setRowHeight(height, row: row) }
    }

    mutating func setColumnWidths(_ widths: [Double]) {
        guard widths.count == columnCount, widths.allSatisfy({ $0.isFinite }) else { return }
        let safe = widths.map { max($0, Self.minimumColumnWidth) }
        let total = safe.reduce(0, +)
        // Dividing again would change them a little each time a file is opened.
        columnWidths = abs(total - 1) < 1e-9 ? safe : safe.map { $0 / total }
    }

    mutating func setRowHeight(_ height: Double, row: Int) {
        guard rowHeights.indices.contains(row), height.isFinite else { return }
        rowHeights[row] = min(max(height, 0), 2000)
    }

    /// Adds an empty row that copies the look of a neighboring row.
    mutating func insertRow(at index: Int, copying source: Int) {
        rows.insert(rows[source].map { Cell(format: $0.format) }, at: index)
        rowHeights.insert(0, at: index)
    }

    mutating func insertColumn(at index: Int, copying source: Int) {
        for row in rows.indices { rows[row].insert(Cell(format: rows[row][source].format), at: index) }
        columnWidths.insert(columnWidths[source], at: index)
        setColumnWidths(columnWidths)
    }

    mutating func removeRows(_ range: ClosedRange<Int>) {
        rows.removeSubrange(range)
        rowHeights.removeSubrange(range)
    }

    mutating func removeColumns(_ range: ClosedRange<Int>) {
        for row in rows.indices { rows[row].removeSubrange(range) }
        columnWidths.removeSubrange(range)
        setColumnWidths(columnWidths)
    }
}
