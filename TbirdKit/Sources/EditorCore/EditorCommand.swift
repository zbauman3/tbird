public enum LetterCase: String, Hashable, Sendable, CaseIterable {
    case lowercase, uppercase, titleCase
}

/// Which units to select.
public enum UnitChoice: Hashable, Sendable {
    /// The one with the cursor.
    case current
    /// Whole units before or after the cursor. The one the cursor is inside does not count.
    case previous(Int = 1), next(Int = 1)
    /// Counted from the start or end of the larger unit with the cursor, such as the last word of
    /// the sentence.
    case first(Int = 1, of: TextUnit), last(Int = 1, of: TextUnit)
}

public enum TableEdge: String, Hashable, Sendable, CaseIterable {
    case before, after
}

/// Everything the editor can do. Menus, shortcuts, the text view, and voice all use these.
///
/// Commands act on the current selection. To act on something else, select it first.
public enum EditorCommand: Hashable, Sendable {
    // Selecting
    case select(Range<Int>)
    case selectAll
    case selectUnit(TextUnit, UnitChoice)
    case move(Direction, TextUnit, extending: Bool)
    /// Moves to the start (`backward`) or end of the unit with the cursor. Unlike `move`, it stays
    /// there when repeated.
    case moveToEdge(Direction, TextUnit, extending: Bool)
    /// Moves to the start of the next or previous heading.
    case moveToHeading(Direction)
    /// Places the cursor at one end of the selection.
    case collapseSelection(Direction)

    // Editing
    case insertText(String)
    case insertParagraph
    /// `addingSpaces` puts spaces around it where it would touch another word.
    case insertContent(RichDocument, addingSpaces: Bool = false)
    /// Pastes text that carries no formatting. It can take on the look of the text it lands in, or
    /// stay plain. Either way it is a separate step from typing when undoing.
    case insertPlainText(String, matchingDestination: Bool, addingSpaces: Bool = false)
    /// Deletes the selection, or the neighboring unit if nothing is selected. With `closingGap`, one
    /// of the two spaces around deleted whole words goes, too: "one two three" becomes "one three".
    case delete(Direction, TextUnit, closingGap: Bool = false)
    /// Replaces text outside the selection, for spelling fixes and find and replace.
    case replaceText(Range<Int>, with: String)
    /// Replaces whole blocks outside the selection, for changes made by other programs. The cursor
    /// stays beside the same text.
    case replaceBlocks(Range<Int>, with: [Block])
    /// Moves the selected content to another position, and keeps it selected.
    case moveSelection(to: Int)
    /// Selects the next or previous match, starting again from the other end if needed.
    case find(FindQuery, Direction)
    case replaceAll(FindQuery, with: String)
    case changeCase(LetterCase)
    case undo
    case redo

    // Formatting
    case toggle(TextToggle)
    case formatText(TextFormatChange)
    /// Formats a range without moving the cursor.
    case formatRange(Range<Int>, TextFormatChange)
    /// Makes text larger or smaller by a number of points, keeping differences between sizes.
    case changeFontSize(by: Double)
    /// Links the selection, or the whole link around the cursor. With neither, inserts the address.
    /// `nil` removes the link.
    case setLink(String?)
    /// Links a range without moving the cursor.
    case addLink(String, to: Range<Int>)
    /// Links to the heading at a position, and keeps working if that heading is renamed.
    case linkToHeading(at: Int)
    /// Remembers the look of the selection, to use on other text with `pasteFormat`.
    case copyFormat
    case pasteFormat
    case formatParagraphs(ParagraphChange)
    /// Formats the paragraphs that a range touches, without moving the cursor.
    case formatParagraphRange(Range<Int>, ParagraphChange)
    /// Puts the paragraphs in a list, or takes them out if they are all in it already.
    case toggleList(ListKind)
    /// Checks or unchecks the checklist items.
    case toggleChecked

    // Tables
    case insertTable(rows: Int, columns: Int)
    case insertTableRow(TableEdge)
    case insertTableColumn(TableEdge)
    case deleteTableRows
    case deleteTableColumns
    case deleteTable
    case setTableColumnWidths([Double])
    case setTableRowHeight(Double)
    case formatCells(CellFormatChange)
    case moveToCell(Direction)
}

extension EditorCommand {
    /// A short name for undo menus and spoken feedback.
    public var title: String {
        switch self {
        case .select, .selectAll, .selectUnit: "Select"
        case .move, .moveToEdge, .moveToHeading, .collapseSelection, .moveToCell: "Move"
        case .insertText, .insertParagraph: "Typing"
        case .insertContent, .insertPlainText: "Paste"
        case .delete: "Delete"
        case .replaceText, .replaceBlocks: "Replace"
        case .moveSelection: "Move Text"
        case .find: "Find"
        case .replaceAll: "Replace All"
        case .setLink(nil): "Remove Link"
        case .setLink, .addLink, .linkToHeading: "Link"
        case .changeCase: "Change Case"
        case .undo: "Undo"
        case .redo: "Redo"
        case .toggle(let toggle):
            switch toggle {
            case .bold: "Bold"
            case .italic: "Italic"
            case .underline: "Underline"
            case .strikethrough: "Strikethrough"
            case .smallCaps: "Small Caps"
            case .superscript: "Superscript"
            case .subscript: "Subscript"
            }
        case .formatText(.clear): "Clear Formatting"
        case .formatText(.link): "Link"
        case .formatText, .formatRange: "Text Formatting"
        case .changeFontSize(let points): points > 0 ? "Bigger" : "Smaller"
        case .copyFormat: "Copy Style"
        case .pasteFormat: "Paste Style"
        case .formatParagraphs, .formatParagraphRange: "Paragraph Formatting"
        case .toggleList: "List"
        case .toggleChecked: "Check Item"
        case .insertTable: "Insert Table"
        case .insertTableRow: "Insert Row"
        case .insertTableColumn: "Insert Column"
        case .deleteTableRows: "Delete Row"
        case .deleteTableColumns: "Delete Column"
        case .deleteTable: "Delete Table"
        case .setTableColumnWidths, .setTableRowHeight: "Resize Table"
        case .formatCells: "Cell Formatting"
        }
    }
}
