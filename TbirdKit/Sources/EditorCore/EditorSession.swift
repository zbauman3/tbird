import Foundation

/// One open document being edited: its content, selection, and undo history.
///
/// This is the single way to change a document. `perform` runs a command, `canPerform` says
/// whether it would do anything, and the format properties describe the selection.
@MainActor
public final class EditorSession {
    public enum Event {
        case contentChanged, selectionChanged
    }

    /// Why text that is still being entered has to be put into the document now.
    public enum InputDeadline {
        /// A command is about to run, so everything has to be finished.
        case command
        /// The document is about to be read. Text that is truly unfinished can stay unfinished.
        case saving
    }

    /// Asks the text view for letters it has not sent yet. Set by the text view.
    public var finishInput: ((InputDeadline) -> Void)?

    public private(set) var document: RichDocument
    public private(set) var selection: Range<Int> = 0..<0
    /// The format for the next typed text, when it differs from the text around the cursor.
    private(set) var pendingFormat: TextFormat?

    /// Whether the latest change to the content was made at the selection, and not in a place that a
    /// command named, such as a change by another program. Views follow the cursor only after the first kind.
    public private(set) var changedAtSelection = false

    public let undoManager: UndoManager
    /// For documents that are only there to read, such as help. No command changes them, but `replaceDocument` does.
    public let isReadOnly: Bool
    private var observers: [(Event) -> Void] = []
    /// The step that undoing goes back to next, if nothing was undone since.
    private weak var latestStep: UndoStep?
    private var isTyping = false
    /// Whether commands belong to one undo step right now, and whether any of them needs one.
    private var step: (needsUndo: Bool, name: String)?
    /// Shared by every open document.
    static var copiedFormat: (text: TextFormat, paragraph: ParagraphFormat)? { didSet { copyCount += 1 } }
    private static var copyCount = 0
    private var eventCount = 0

    /// Compare this to find out whether anything happened. While it stays equal, `isActive`, the
    /// formats, and `canPerform` give the same answers, except for undoing and redoing.
    public struct Moment: Hashable, Sendable {
        fileprivate let events: Int, copies: Int
    }

    public var moment: Moment { Moment(events: eventCount, copies: Self.copyCount) }

    public init(document: RichDocument = RichDocument(), undoManager: UndoManager = UndoManager(), isReadOnly: Bool = false) {
        self.document = document
        self.undoManager = undoManager
        self.isReadOnly = isReadOnly
    }

    /// Calls a closure after every change. Observers stay for the life of the session.
    public func observe(_ observer: @escaping (Event) -> Void) {
        observers.append(observer)
    }

    /// Loads different content, such as when a file is reverted. This cannot be undone.
    public func replaceDocument(_ document: RichDocument) {
        finishInput?(.command)
        undoManager.removeAllActions(withTarget: self)
        self.document = document
        selection = document.clamped(selection)
        pendingFormat = nil
        isTyping = false
        changedAtSelection = false
        notify(.contentChanged)
    }

    /// Makes the next typing a separate undo step. Call this when the document is saved.
    public func endTyping() {
        finishInput?(.saving)
        isTyping = false
    }

    /// Puts text that is still being entered into the document, as each command does. Call this before
    /// working out a change from the document's content.
    public func finishTyping() { finishInput?(.command) }

    // MARK: Running commands

    /// Whether a command would do something right now.
    public func canPerform(_ command: EditorCommand) -> Bool {
        if isReadOnly, !command.onlyReads { return false }
        switch command {
        case .undo: return undoManager.canUndo
        case .redo: return undoManager.canRedo
        case .select, .selectAll, .moveToEdge, .collapseSelection: return true
        case .move(let direction, let unit, let extending):
            let edge = direction == .backward ? selection.lowerBound : selection.upperBound
            return !extending && !selection.isEmpty || !navigator.neighbor(unit, direction, from: edge).isEmpty
        case .selectUnit(let unit, let choice): return navigator.range(of: unit, choice, from: selection) != nil
        case .moveToHeading(let direction): return heading(direction) != nil
        case .insertText, .insertParagraph, .insertContent, .replaceText, .replaceBlocks, .formatPlaces: return true
        case .insertPlainText(let text, _, _): return !text.isEmpty
        case .formatParagraphs(.checked): return canPerform(.toggleChecked)
        case .toggle, .formatText, .copyStyles, .formatParagraphs, .toggleList: return true
        case .find(let query, _), .replaceAll(let query, _): return document.match(for: query, .forward, of: 0..<0) != nil
        case .setLink(let address):
            return address.map { LinkAddress.completed($0) != nil } ?? (selectedLink != nil)
        case .addLink(let address, _): return LinkAddress.completed(address) != nil
        case .writeLink(_, to: .heading(let position)): return document.outline.contains { $0.position == position }
        case .writeLink(_, to: .address(let address)): return LinkAddress.completed(address) != nil
        case .writeLink(_, to: nil): return selectedLink != nil
        case .pasteStyles: return Self.copiedFormat != nil
        case .delete(let direction, let unit, _):
            // Going backward into a table only moves the cursor there.
            return deletingRemovesFormat(direction, unit) || !rangeToDelete(direction, unit).isEmpty
                || direction == .backward && selection.lowerBound > 0
        case .changeCase: return !selection.isEmpty
        case .formatTyping: return selection.isEmpty
        case .moveSelection(let target):
            return !selection.isEmpty && (target < selection.lowerBound || target > selection.upperBound)
        case .toggleChecked: return selectedParagraphs.contains { $0.paragraph.format.list?.kind == .checklist }
        case .insertTable: return !selectedParagraphs.contains { $0.location.isInTable }
        case .insertTableRow, .insertTableColumn, .deleteTableRows, .deleteTableColumns, .deleteTable,
             .setTableColumnWidths, .setTableRowHeight, .formatCells, .moveToCell:
            return selectedCells != nil
        }
    }

    /// Runs a command. Returns `false` if it does not apply right now.
    @discardableResult
    public func perform(_ command: EditorCommand) -> Bool {
        finishInput?(.command)
        guard canPerform(command) else { return false }
        switch command {
        case .undo:
            isTyping = false
            undoManager.undo()
        case .redo:
            isTyping = false
            undoManager.redo()
        case .select(let range): select(range)
        case .selectAll: select(0..<document.length)
        case .selectUnit(let unit, let choice):
            if let range = navigator.range(of: unit, choice, from: selection) { select(range) }
        case .move(let direction, let unit, let extending): move(direction, unit, extending: extending)
        case .moveToEdge(let direction, let unit, let extending): moveToEdge(direction, unit, extending: extending)
        case .moveToHeading(let direction):
            if let position = heading(direction) { select(position..<position) }
        case .collapseSelection(let direction):
            let position = direction == .backward ? selection.lowerBound : selection.upperBound
            select(position..<position)
        case .moveToCell(let direction): moveToCell(direction)
        case .toggle(let toggle): format(toggle.change(to: !isOn(toggle)), named: command.title)
        case .formatText(let change): format(change, named: command.title)
        case .formatTyping(let format): type(in: format)
        case .find(let query, let direction): find(query, direction)
        case .copyStyles: copyStyles()
        case .pasteStyles: pasteStyles()
        default: edit(command)
        }
        return true
    }

    /// Whether the selection already looks the way a command would make it. Menus show this as a
    /// checkmark.
    public func isActive(_ command: EditorCommand) -> Bool {
        var paragraphs: some Collection<ParagraphFormat> { selectedParagraphs.lazy.map(\.paragraph.format) }
        switch command {
        case .toggle(let toggle): return isOn(toggle)
        case .formatText(let change):
            guard change != .clear else { return false }
            let old = directFormat
            var format = old
            change.apply(to: &format)
            return format == old
        case .formatParagraphs(let change):
            if case .indent = change { return false }
            return paragraphs.allSatisfy { format in
                var changed = format
                change.apply(to: &changed)
                return changed == format
            }
        case .toggleList(let kind): return paragraphs.allSatisfy { $0.list?.kind == kind }
        case .toggleChecked:
            let items = paragraphs.compactMap(\.list).filter { $0.kind == .checklist }
            return !items.isEmpty && items.allSatisfy(\.isChecked)
        case .formatCells(let change):
            guard let cells = selectedCells, let table = document.table(at: cells.block) else { return false }
            return cells.rows.allSatisfy { row in
                cells.columns.allSatisfy { column in
                    var changed = table.rows[row][column].format
                    change.apply(to: &changed)
                    return changed == table.rows[row][column].format
                }
            }
        default: return false
        }
    }

    var navigator: TextNavigator { TextNavigator(document) }

    func select(_ range: Range<Int>) {
        let range = document.clamped(range)
        guard range != selection else { return }
        selection = range
        pendingFormat = nil
        isTyping = false
        notify(.selectionChanged)
    }

    /// Sets the format for the next typed text.
    func type(in format: TextFormat) {
        pendingFormat = format
        isTyping = false
        notify(.selectionChanged)
    }

    // MARK: Editing

    private func edit(_ command: EditorCommand) {
        let selection = selection
        switch command {
        case .insertText(let text):
            guard !text.isEmpty else { return }
            if text == "\n" { return insertParagraph() }
            let content = paragraphsMatchingSelection(from: text)
            commit(named: command.title, joinsTyping: selection.isEmpty && content.count == 1) { document, cursor in
                cursor = Range(at: document.replace(selection, with: content.map { .paragraph($0) }))
            }
        case .insertParagraph: insertParagraph()
        case .insertContent(let content, let addingSpaces):
            let spaces = addingSpaces ? document.spaces(for: content, replacing: selection) : ("", "")
            let blocks = removingUsedAnchors(from: content.blocks)
            commit(named: command.title) { document, cursor in
                cursor = Range(at: document.replace(selection, withFormatted: blocks))
                Self.add(spaces, around: &cursor, startingAt: selection.lowerBound, in: &document)
            }
        case .insertPlainText(let text, let matchingDestination, let addingSpaces):
            let content = matchingDestination ? paragraphsMatchingSelection(from: text) : RichDocument.paragraphs(from: text)
            let spaces = addingSpaces ? document.spaces(for: RichDocument(text: text), replacing: selection) : ("", "")
            commit(named: command.title) { document, cursor in
                cursor = Range(at: document.replace(selection, with: content.map { .paragraph($0) }))
                Self.add(spaces, around: &cursor, startingAt: selection.lowerBound, in: &document)
            }
        case .replaceText(let replacements):
            let replacements = replacements.map { TextReplacement(document.clamped($0.range), with: $0.text) }
            commit(named: command.title, atSelection: false) { document, cursor in document.replace(replacements, keeping: &cursor) }
        case .replaceBlocks(let replacements):
            commit(named: command.title, atSelection: false) { document, cursor in document.replaceBlocks(replacements, keeping: &cursor) }
        case .delete(let direction, let unit, let closingGap): delete(direction, unit, closingGap: closingGap)
        case .moveSelection(let target):
            let content = document.content(in: selection).blocks
            commit(named: command.title) { document, cursor in
                if target > selection.upperBound {
                    let before = document.length
                    let end = document.replace(target..<target, withFormatted: content)
                    let inserted = document.length
                    document.replace(selection, with: [])
                    let removed = inserted - document.length
                    cursor = (end - (inserted - before) - removed)..<(end - removed)
                } else {
                    document.replace(selection, with: [])
                    cursor = target..<document.replace(target..<target, withFormatted: content)
                }
            }
        case .replaceAll(let query, let text):
            let replacements = document.matches(for: query).map { TextReplacement($0, with: text) }
            commit(named: command.title) { document, cursor in
                cursor = Range(at: selection.lowerBound)
                document.replace(replacements, keeping: &cursor)
            }
        case .setLink(let address): setLink(address.flatMap(LinkAddress.completed))
        case .addLink(let address, let range):
            let range = document.clamped(range)
            let link = LinkAddress.completed(address)
            commit(named: command.title, atSelection: false) { document, _ in document.transformRuns(in: range) { run, _ in run.format.link = link } }
        case .formatPlaces(let places, let changes):
            commit(named: command.title, atSelection: false) { document, _ in document.format(places.map(document.clamped), changes) }
        case .writeLink(let text, let target): writeLink(text, to: target)
        case .changeCase(let letterCase):
            commit(named: command.title) { document, cursor in
                let before = document.length
                Self.change(letterCase, in: selection, of: &document)
                cursor = selection.lowerBound..<(selection.upperBound + document.length - before)
            }
        case .formatParagraphs(let change): formatParagraphs(named: command.title) { change.apply(to: &$0) }
        case .toggleList(let kind):
            let isOn = selectedParagraphs.allSatisfy { $0.paragraph.format.list?.kind == kind }
            formatParagraphs(named: command.title) { ParagraphChange.list(isOn ? nil : kind).apply(to: &$0) }
        case .toggleChecked:
            let items = selectedParagraphs.compactMap(\.paragraph.format.list).filter { $0.kind == .checklist }
            let isOn = items.allSatisfy(\.isChecked)
            formatParagraphs(named: command.title) { ParagraphChange.checked(!isOn).apply(to: &$0) }
        case .insertTable(let rows, let columns): insertTable(rows: rows, columns: columns)
        default: editTable(command)
        }
    }

    /// A copied heading does not take over the links to the original.
    private func removingUsedAnchors(from content: [Block]) -> [Block] {
        guard RichDocument(content).paragraphs.contains(where: { $0.paragraph.format.anchor != nil }) else { return content }
        let staying = document.paragraphs.filter { selection.isEmpty || $0.start < selection.lowerBound || $0.end > selection.upperBound }
        let used = Set(staying.compactMap(\.paragraph.format.anchor))
        return content.map { block in
            block.mapParagraphs { paragraph in
                var paragraph = paragraph
                if let anchor = paragraph.format.anchor, used.contains(anchor) { paragraph.format.anchor = nil }
                return paragraph
            }
        }
    }

    /// Text that looks like the selection, or like what would be typed at the cursor.
    private func paragraphsMatchingSelection(from text: String) -> [Paragraph] {
        RichDocument.paragraphs(from: text, format: firstParagraph.paragraph.format, textFormat: directFormat)
    }

    private func insertParagraph() {
        let item = firstParagraph
        var format = item.paragraph.format
        // Return on an empty list item leaves the list, one level at a time.
        if selection.isEmpty, item.length == 0, format.list != nil {
            formatParagraphs(named: "Typing") {
                if $0.indent > 0 { $0.indent -= 1 } else { $0.list = nil }
            }
            return
        }
        if selection == 0..<0, item.location.isInTable {
            // Nobody can put the cursor above a table that starts the document, so this makes room there.
            commit(named: "Typing") { document, _ in document.insertParagraph(atBlock: 0) }
            return
        }
        var next = format
        next.list?.isChecked = false
        // Links follow the text of a heading, also when it moves down.
        if selection.isEmpty, selection.lowerBound == item.start, item.length > 0 { format.anchor = nil } else { next.anchor = nil }
        // Text after a heading is normal text.
        if selection.upperBound == item.end { next.style = .normal }
        let textFormat = next.style == format.style ? directFormat : TextFormat()
        let selection = selection
        commit(named: "Typing") { document, cursor in
            cursor = Range(at: document.replace(selection, with: [
                .paragraph(Paragraph([], format: format)), .paragraph(Paragraph([], format: next)),
            ]))
        }
        keepTyping(in: textFormat)
    }

    /// Gives the next typed text a format, such as the one of text that is gone now. Links do not go on.
    func keepTyping(in format: TextFormat) {
        var format = format
        format.link = inheritedFormat.link
        if format != inheritedFormat { type(in: format) }
    }

    /// Adds spaces around content that was just inserted. The cursor ends up after them.
    private static func add(_ spaces: (before: String, after: String), around cursor: inout Range<Int>, startingAt start: Int, in document: inout RichDocument) {
        // The end first, so that the start stays right.
        for (space, position) in [(spaces.after, cursor.upperBound), (spaces.before, start)] where !space.isEmpty {
            let format = document.paragraph(at: position).paragraph.format
            let content = RichDocument.paragraphs(from: space, format: format, textFormat: document.textFormat(at: position))
            document.replace(position..<position, with: content.map { .paragraph($0) })
            cursor = Range(at: cursor.upperBound + space.utf16.count)
        }
    }

    /// Deleting backward at the start of a list item or indented paragraph removes that first.
    private func deletingRemovesFormat(_ direction: Direction, _ unit: TextUnit) -> Bool {
        let item = firstParagraph, format = item.paragraph.format
        return selection.isEmpty && direction == .backward && unit == .character && selection.lowerBound == item.start
            && (format.list != nil || format.indent > 0)
    }

    /// The selection, or what is beside the cursor. Empty at the edge of a table or of a cell.
    private func rangeToDelete(_ direction: Direction, _ unit: TextUnit) -> Range<Int> {
        guard selection.isEmpty else { return selection }
        let range = navigator.neighbor(unit, direction, from: selection.lowerBound)
        // Only someone who asks to delete everything means the table beside the cursor, too.
        return unit == .document ? range : document.upToTableEdge(range, from: direction == .backward ? .forward : .backward)
    }

    private func delete(_ direction: Direction, _ unit: TextUnit, closingGap: Bool) {
        if deletingRemovesFormat(direction, unit) {
            formatParagraphs(named: "Delete") {
                if $0.list != nil { $0.list = nil } else { $0.indent -= 1 }
            }
            return
        }
        var range = rangeToDelete(direction, unit)
        if range.isEmpty { return select(Range(at: selection.lowerBound - 1)) }
        if closingGap, !selection.isEmpty { range = document.closingGap(around: range) }
        let format = directFormat
        commit(named: "Delete") { document, cursor in
            document.replace(range, with: [])
            cursor = Range(at: range.lowerBound)
        }
        // Text typed in place of deleted text keeps its look.
        keepTyping(in: format)
    }

    // MARK: Undo

    /// Makes one undo step of all commands that run inside, or none if they change nothing. Without a
    /// name, it gets the one of the last command. `undo` and `redo` do not belong inside.
    ///
    /// If `commands` throws, the document and the selection go back to how they were. Inside of another
    /// step, that only happens if the error gets out of the outer one, too.
    public func performAsOneStep(named name: String? = nil, _ commands: () throws -> Void) rethrows {
        guard step == nil else { return try commands() }
        finishInput?(.command)
        let before = (document: document, selection: selection, format: pendingFormat)
        step = (false, "")
        do {
            try commands()
        } catch {
            step = nil
            let event: Event? = document != before.document ? .contentChanged : selection != before.selection || pendingFormat != before.format ? .selectionChanged : nil
            (document, selection, pendingFormat) = before
            isTyping = false
            if let event { notify(event) }
            throw error
        }
        let finished = step
        step = nil
        guard let finished, finished.needsUndo else { return }
        if document != before.document {
            registerUndo(to: before.document, before.selection, before.format, named: name ?? finished.name)
        } else {
            // There is no undo step that more typing could join.
            isTyping = false
        }
    }

    func commit(named name: String, joinsTyping: Bool = false, atSelection: Bool = true, _ change: (inout RichDocument, inout Range<Int>) -> Void) {
        let before = (document: document, selection: selection, format: pendingFormat)
        // Work on a copy, so that a change can still read the session's current document.
        var changed = document
        var cursor = selection
        change(&changed, &cursor)
        document = changed
        selection = document.clamped(cursor)
        guard document != before.document else {
            if selection != before.selection {
                pendingFormat = nil
                notify(.selectionChanged)
            }
            return
        }
        pendingFormat = nil
        changedAtSelection = atSelection
        // A run of typing is one undo step.
        if joinsTyping && isTyping {
            // The step that is already there covers it.
        } else if step != nil {
            step = (true, name)
        } else {
            registerUndo(to: before.document, before.selection, before.format, named: name)
        }
        isTyping = joinsTyping
        notify(.contentChanged)
    }

    /// `format` is the one that was set for the next typed text, so that text typed after undoing gets it, too.
    private func registerUndo(to document: RichDocument, _ selection: Range<Int>, _ format: TextFormat?, named name: String) {
        latestStep?.shorten(followedBy: document)
        let step = UndoStep(document)
        latestStep = step
        let atSelection = changedAtSelection
        // Otherwise, the undo manager makes one step of everything that happens in one event. Several spoken
        // phrases can arrive in one, and undoing the last must not take back the others.
        let groupsByEvent = undoManager.groupsByEvent
        undoManager.groupsByEvent = false
        defer { undoManager.groupsByEvent = groupsByEvent }
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { session in
            MainActor.assumeIsolated { session.restore(step.document(before: session.document), selection, format, named: name, atSelection: atSelection) }
        }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    private func restore(_ document: RichDocument, _ selection: Range<Int>, _ format: TextFormat?, named name: String, atSelection: Bool) {
        // Undo does not always come through `perform`. Text that is only on screen has to go first.
        finishInput?(.saving)
        changedAtSelection = atSelection
        registerUndo(to: self.document, self.selection, pendingFormat, named: name)
        self.document = document
        self.selection = selection
        pendingFormat = format
        isTyping = false
        notify(.contentChanged)
    }

    private func notify(_ event: Event) {
        eventCount += 1
        for observer in observers { observer(event) }
    }
}
