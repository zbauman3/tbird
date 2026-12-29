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
    /// A single one, counted in the same way: the third word of the sentence, or the second to last one.
    case number(Int, of: TextUnit, fromEnd: Bool = false)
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
    /// Replaces text in one or many places outside the selection, for spelling fixes and find and replace.
    /// They go in order, and do not overlap. The cursor stays beside the same text.
    case replaceText([TextReplacement])
    /// Replaces whole blocks outside the selection, for changes made by other programs. The cursor
    /// stays beside the same text.
    case replaceBlocks([BlockReplacement])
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
    /// Sets the whole look of the next typed text, whatever is beside the cursor. Needs a cursor, not a selection.
    case formatTyping(TextFormat)
    /// Formats many places in one pass, without moving the cursor. Each one gets all changes, in this order.
    case formatPlaces([Range<Int>], [FormatChange])
    /// Links the selection, or the whole link around the cursor. With neither, inserts the address.
    /// `nil` removes the link.
    case setLink(String?)
    /// Links a range without moving the cursor.
    case addLink(String, to: Range<Int>)
    /// Puts linked text in place of the selection, or at the cursor, and the cursor after it. Without a text, what is
    /// selected stays, or the text says where the link goes. Without a target, the text is not a link.
    case writeLink(String?, to: LinkTarget?)
    /// Remembers the look of the selection, to use on other text with `pasteStyles`.
    case copyStyles
    case pasteStyles
    case formatParagraphs(ParagraphChange)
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
        case .setLink(nil), .writeLink(_, to: nil): "Remove Link"
        case .setLink, .addLink, .writeLink: "Link"
        case .changeCase: "Change Case"
        case .undo: "Undo"
        case .redo: "Redo"
        case .toggle(let toggle):
            switch toggle {
            case .bold: "Bold"
            case .italic: "Italic"
            case .underline: "Underline"
            case .strikethrough: "Strikethrough"
            case .superscript: "Superscript"
            case .subscript: "Subscript"
            }
        case .formatText(.clear): "Clear Styles"
        case .formatText(.link): "Link"
        case .formatText, .formatTyping, .formatPlaces: "Text Styles"
        case .copyStyles: "Copy Styles"
        case .pasteStyles: "Paste Styles"
        case .formatParagraphs: "Paragraph Styles"
        case .toggleList: "List"
        case .toggleChecked: "Check Item"
        case .insertTable: "Insert Table"
        case .insertTableRow: "Insert Row"
        case .insertTableColumn: "Insert Column"
        case .deleteTableRows: "Delete Row"
        case .deleteTableColumns: "Delete Column"
        case .deleteTable: "Delete Table"
        case .setTableColumnWidths, .setTableRowHeight: "Resize Table"
        case .formatCells: "Cell Styles"
        }
    }
}

extension EditorCommand {
    /// Whether a command never changes the document. Moving to another cell can, because it adds a row after the last one.
    var onlyReads: Bool {
        switch self {
        case .select, .selectAll, .selectUnit, .move, .moveToEdge, .moveToHeading, .collapseSelection, .find, .copyStyles: true
        default: false
        }
    }
}

public enum LinkTarget: Hashable, Sendable {
    /// As someone would type it. See `LinkAddress`.
    case address(String)
    /// The heading at a position. The link keeps working if that heading is renamed.
    case heading(at: Int)
}

/// A change to the look of a place: its text, the paragraphs it touches, or the table cells it touches.
public enum FormatChange: Hashable, Sendable {
    case text(TextFormatChange), paragraph(ParagraphChange), cell(CellFormatChange)
}

public struct TextReplacement: Hashable, Sendable {
    public var range: Range<Int>
    /// Takes on the look of the text that it replaces.
    public var text: String

    public init(_ range: Range<Int>, with text: String) {
        self.range = range
        self.text = text
    }
}

public struct BlockReplacement: Hashable, Sendable {
    /// The blocks to take out. Empty to only add some.
    public var range: Range<Int>
    public var blocks: [Block]

    public init(_ range: Range<Int>, with blocks: [Block]) {
        self.range = range
        self.blocks = blocks
    }
}
