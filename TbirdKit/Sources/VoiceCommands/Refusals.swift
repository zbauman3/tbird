import Decisions
import EditorCore

/// Why a command does not apply right now, and what to say instead. Every refusal is shown to the
/// user, so keep them short and helpful.
enum Refusals {
    static let nothingSelected = "Nothing is selected. Try “select last word”."

    static func reason(for command: EditorCommand) -> String {
        switch command {
        case .undo: "There is nothing to undo."
        case .redo: "There is nothing to redo."
        case .selectUnit(let unit, .previous): "There is no \(unit.rawValue) before the cursor."
        case .selectUnit(let unit, .next): "There is no \(unit.rawValue) after the cursor."
        case .selectUnit(let unit, .number(let number, _, let isFromEnd)): "There is no \(Words.ordinal(number)) \(isFromEnd ? "to last " : "")\(unit.rawValue) here."
        case .selectUnit(let unit, _): "There is no \(unit.rawValue) here."
        case .moveToHeading(.forward): "There is no heading after the cursor."
        case .moveToHeading(.backward): "There is no heading before the cursor."
        case .find(let query, _), .replaceAll(let query, _): "“\(query.text)” is not in the document."
        case .delete: "There is nothing to delete here."
        case .changeCase: nothingSelected
        case .pasteStyles: "No styles have been copied yet. Try “copy styles” first."
        case .setLink(nil): "There is no link here."
        case .toggleChecked, .formatParagraphs(.checked): "The cursor is not in a checklist. Try “make this a checklist”."
        case .insertTableRow, .insertTableColumn, .deleteTableRows, .deleteTableColumns, .deleteTable, .formatCells, .moveToCell,
             .setTableColumnWidths, .setTableRowHeight:
            "The cursor is not in a table."
        default: "“\(command.title)” does not work here."
        }
    }
}
