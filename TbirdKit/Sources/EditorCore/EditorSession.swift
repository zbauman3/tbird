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
    private var pendingFormat: TextFormat?

    public let undoManager: UndoManager
    private var observers: [(Event) -> Void] = []
    private var isTyping = false
    /// Whether commands belong to one undo step right now, and whether any of them needs one.
    private var step: (needsUndo: Bool, name: String)?
    /// Shared by every open document.
    private static var copiedFormat: (text: TextFormat, paragraph: ParagraphFormat)?

    public init(document: RichDocument = RichDocument(), undoManager: UndoManager = UndoManager()) {
        self.document = document
        self.undoManager = undoManager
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
        notify(.contentChanged)
    }

    /// Makes the next typing a separate undo step. Call this when the document is saved.
    public func endTyping() {
        finishInput?(.saving)
        isTyping = false
    }

    // MARK: Describing the selection

    public var selectedText: String {
        document.content(in: selection).text
    }

    public var selectedParagraphs: [LocatedParagraph] {
        document.paragraphs(touching: selection)
    }

    /// The format of the selection's first character, or of the next typed text.
    /// It includes only what was set directly, not what comes from the paragraph style.
    public var directFormat: TextFormat {
        if selection.isEmpty { return pendingFormat ?? inheritedFormat }
        return selectedRuns.first?.0.format ?? TextFormat()
    }

    /// The format as it appears, including the paragraph style.
    public var visibleFormat: TextFormat {
        directFormat.filled(from: selectedParagraphs[0].paragraph.format.style.textFormat)
    }

    public func isOn(_ toggle: TextToggle) -> Bool {
        if selection.isEmpty { return toggle.isOn(in: visibleFormat) }
        let runs = selectedRuns
        return !runs.isEmpty && runs.allSatisfy { toggle.isOn(in: $0.0.format.filled(from: $0.1.textFormat)) }
    }

    /// The address of the link the selection starts in.
    public var selectedLink: String? {
        if !selection.isEmpty, let link = directFormat.link { return link }
        guard let range = document.linkRange(at: selection.lowerBound) else { return nil }
        let item = document.paragraphs(touching: range)[0]
        return item.paragraph.runs(in: (range.lowerBound - item.start)..<item.length).first?.format.link
    }

    /// The table cells the selection touches, or `nil` when it is not inside one table.
    public var selectedCells: (block: Int, rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        var block: Int?, rows: [Int] = [], columns: [Int] = []
        for item in selectedParagraphs {
            guard case .cell(let itemBlock, let row, let column, _) = item.location, block ?? itemBlock == itemBlock else { return nil }
            block = itemBlock
            rows.append(row)
            columns.append(column)
        }
        guard let block else { return nil }
        return (block, rows.min()!...rows.max()!, columns.min()!...columns.max()!)
    }

    private var selectedRuns: [(Run, NamedStyle)] {
        selectedParagraphs.flatMap { item in
            let local = max(selection.lowerBound - item.start, 0)..<max(min(selection.upperBound, item.end) - item.start, 0)
            return item.paragraph.runs(in: local).map { ($0, item.paragraph.format.style) }
        }
    }

    /// Typed text looks like the text before the cursor, except that links do not grow at their end.
    private var inheritedFormat: TextFormat {
        let item = document.paragraphs(touching: selection.lowerBound..<selection.lowerBound)[0]
        let offset = selection.lowerBound - item.start
        let after = offset < item.length ? item.paragraph.runs(in: offset..<item.length).first?.format : nil
        var format = offset > 0 ? item.paragraph.runs(in: 0..<offset).last!.format : after ?? TextFormat()
        if format.link != after?.link || offset == 0 { format.link = nil }
        return format
    }

    // MARK: Running commands

    /// Whether a command would do something right now.
    public func canPerform(_ command: EditorCommand) -> Bool {
        switch command {
        case .undo: return undoManager.canUndo
        case .redo: return undoManager.canRedo
        case .select, .selectAll, .moveToEdge, .collapseSelection: return true
        case .move(let direction, let unit, let extending):
            let edge = direction == .backward ? selection.lowerBound : selection.upperBound
            return !extending && !selection.isEmpty || !navigator.neighbor(unit, direction, from: edge).isEmpty
        case .selectUnit(let unit, let choice): return navigator.range(of: unit, choice, from: selection) != nil
        case .moveToHeading(let direction): return heading(direction) != nil
        case .insertText, .insertParagraph, .insertContent, .replaceText: return true
        case .insertPlainText(let text, _, _): return !text.isEmpty
        case .formatParagraphs(.checked): return canPerform(.toggleChecked)
        case .toggle, .formatText, .changeFontSize, .copyFormat, .formatParagraphs, .toggleList: return true
        case .find(let query, _), .replaceAll(let query, _): return !document.matches(for: query).isEmpty
        case .setLink(let address):
            return address.map { LinkAddress.completed($0) != nil } ?? (selectedLink != nil)
        case .addLink(let address, _): return LinkAddress.completed(address) != nil
        case .linkToHeading(let position): return document.outline.contains { $0.position == position }
        case .pasteFormat: return Self.copiedFormat != nil
        case .delete(let direction, let unit, _):
            return !selection.isEmpty || deletingRemovesFormat(direction, unit)
                || !navigator.neighbor(unit, direction, from: selection.lowerBound).isEmpty
        case .changeCase: return !selection.isEmpty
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
        case .find(let query, let direction): find(query, direction)
        case .changeFontSize(let points): changeFontSize(by: points)
        case .copyFormat:
            var text = directFormat
            text.link = nil
            Self.copiedFormat = (text, selectedParagraphs[0].paragraph.format)
        case .pasteFormat: pasteFormat()
        default: edit(command)
        }
        return true
    }

    /// Whether the selection already looks the way a command would make it. Menus show this as a
    /// checkmark.
    public func isActive(_ command: EditorCommand) -> Bool {
        let paragraphs = selectedParagraphs.map(\.paragraph.format)
        switch command {
        case .toggle(let toggle): return isOn(toggle)
        case .formatText(let change):
            var format = directFormat
            change.apply(to: &format)
            return change != .clear && format == directFormat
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

    private var navigator: TextNavigator { TextNavigator(document) }

    private func select(_ range: Range<Int>) {
        let range = document.clamped(range)
        guard range != selection else { return }
        selection = range
        pendingFormat = nil
        isTyping = false
        notify(.selectionChanged)
    }

    private func move(_ direction: Direction, _ unit: TextUnit, extending: Bool) {
        // Like the arrow keys, which only end a selection.
        if unit == .character, !extending, !selection.isEmpty {
            let edge = direction == .backward ? selection.lowerBound : selection.upperBound
            return select(edge..<edge)
        }
        switch direction {
        case .backward:
            let target = navigator.neighbor(unit, direction, from: selection.lowerBound).lowerBound
            select(target..<(extending ? selection.upperBound : target))
        case .forward:
            let target = navigator.neighbor(unit, direction, from: selection.upperBound).upperBound
            select((extending ? selection.lowerBound : target)..<target)
        }
    }

    private func moveToEdge(_ direction: Direction, _ unit: TextUnit, extending: Bool) {
        switch direction {
        case .backward:
            let target = navigator.unit(unit, at: selection.lowerBound).lowerBound
            select(target..<(extending ? selection.upperBound : target))
        case .forward:
            let target = navigator.unit(unit, at: selection.upperBound).upperBound
            select((extending ? min(selection.lowerBound, target) : target)..<target)
        }
    }

    private func heading(_ direction: Direction) -> Int? {
        let positions = document.outline.map(\.position)
        return switch direction {
        case .backward: positions.last { $0 < selection.lowerBound }
        case .forward: positions.first { $0 > selection.lowerBound }
        }
    }

    private func moveToCell(_ direction: Direction) {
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

    // MARK: Editing

    private func format(_ change: TextFormatChange, named name: String) {
        if selection.isEmpty {
            var format = directFormat
            change.apply(to: &format)
            pendingFormat = format
            isTyping = false
            notify(.selectionChanged)
        } else {
            commit(named: name) { document, _ in
                document.transformRuns(in: selection) { change.apply(to: &$0.format) }
            }
        }
    }

    private func changeFontSize(by points: Double) {
        if selection.isEmpty {
            format(.fontSize((visibleFormat.fontSize ?? 14) + points), named: "Font Size")
            return
        }
        commit(named: "Font Size") { document, _ in
            for item in selectedParagraphs {
                let base = item.paragraph.format.style.textFormat.fontSize ?? 14
                let part = max(item.start, selection.lowerBound)..<max(item.start, min(item.end, selection.upperBound))
                document.transformRuns(in: part) {
                    TextFormatChange.fontSize(($0.format.fontSize ?? base) + points).apply(to: &$0.format)
                }
            }
        }
    }

    /// With text selected, only the text changes, unless whole paragraphs are selected.
    private func pasteFormat() {
        guard let copied = Self.copiedFormat else { return }
        let items = selectedParagraphs
        let coversParagraphs = selection.isEmpty || selection.lowerBound <= items[0].start && selection.upperBound >= items.last!.end
        commit(named: "Paste Style") { document, _ in
            let range = selection.isEmpty ? items[0].range : selection
            document.transformRuns(in: range) { run in
                let link = run.format.link
                run.format = copied.text
                run.format.link = link
            }
            if coversParagraphs {
                for item in items {
                    document.updateParagraph(at: item.location) { paragraph in
                        let isChecked = paragraph.format.list?.isChecked ?? false
                        let anchor = paragraph.format.anchor
                        paragraph.format = copied.paragraph
                        paragraph.format.anchor = anchor
                        paragraph.format.list?.isChecked = isChecked
                    }
                }
            }
        }
    }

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
        case .replaceText(let range, let text):
            let range = document.clamped(range)
            let item = document.paragraphs(touching: range)[0]
            let format = document.textFormat(at: range.lowerBound)
            let content = text.isEmpty ? [] : RichDocument.paragraphs(from: text, format: item.paragraph.format, textFormat: format)
            commit(named: command.title) { document, cursor in
                let end = document.replace(range, with: content.map { .paragraph($0) })
                // Keep the cursor beside the same text when the change is before it.
                if selection.lowerBound >= range.upperBound {
                    let shift = end - range.upperBound
                    cursor = (selection.lowerBound + shift)..<(selection.upperBound + shift)
                } else if selection.upperBound > range.lowerBound {
                    cursor = Range(at: end)
                }
            }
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
            let matches = document.matches(for: query)
            commit(named: command.title) { document, cursor in
                // The cursor stays at the same place in the text.
                var position = selection.lowerBound
                for range in matches.reversed() {
                    let before = document.length
                    let format = document.paragraphs(touching: range)[0].paragraph.format
                    let content = RichDocument.paragraphs(from: text, format: format, textFormat: document.textFormat(at: range.lowerBound))
                    document.replace(range, with: text.isEmpty ? [] : content.map { .paragraph($0) })
                    if range.upperBound <= selection.lowerBound {
                        position += document.length - before
                    } else if range.lowerBound < selection.lowerBound {
                        position = range.lowerBound
                    }
                }
                cursor = Range(at: min(position, document.length))
            }
        case .setLink(let address): setLink(address.flatMap(LinkAddress.completed))
        case .addLink(let address, let range):
            let range = document.clamped(range)
            let link = LinkAddress.completed(address)
            commit(named: command.title) { document, _ in document.transformRuns(in: range) { $0.format.link = link } }
        case .linkToHeading(let position): link(toHeadingAt: position)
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
        let format = selection.isEmpty ? directFormat : selectedRuns.first?.0.format ?? TextFormat()
        return RichDocument.paragraphs(from: text, format: selectedParagraphs[0].paragraph.format, textFormat: format)
    }

    private func find(_ query: FindQuery, _ direction: Direction) {
        let matches = document.matches(for: query)
        let found = switch direction {
        case .forward: matches.first { $0.lowerBound >= selection.upperBound } ?? matches.first
        case .backward: matches.last { $0.upperBound <= selection.lowerBound } ?? matches.last
        }
        if let found { select(found) }
    }

    private func setLink(_ address: String?, headingTitle: String? = nil, prepare: (inout RichDocument) -> Void = { _ in }) {
        let selection = selection
        let target = selection.isEmpty ? document.linkRange(at: selection.lowerBound) : selection
        let format = directFormat
        commit(named: address == nil ? "Remove Link" : "Link") { document, cursor in
            prepare(&document)
            if let target {
                document.transformRuns(in: target) { $0.format.link = address }
            } else if let address {
                var format = format
                format.link = address
                let title = headingTitle ?? address.replacingOccurrences(of: "mailto:", with: "")
                let paragraph = document.paragraphs(touching: selection)[0].paragraph.format
                cursor = Range(at: document.replace(selection, with: [.paragraph(Paragraph([Run(title, format)], format: paragraph))]))
            }
        }
    }

    private func link(toHeadingAt position: Int) {
        guard let heading = document.paragraphs.first(where: { $0.start == position }) else { return }
        let anchor = heading.paragraph.format.anchor ?? String(UUID().uuidString.prefix(8)).lowercased()
        setLink("#" + anchor, headingTitle: heading.paragraph.text) { document in
            document.updateParagraph(at: heading.location) { $0.format.anchor = anchor }
        }
    }

    private func insertParagraph() {
        let item = selectedParagraphs[0]
        var format = item.paragraph.format
        // Return on an empty list item leaves the list, one level at a time.
        if selection.isEmpty, item.length == 0, format.list != nil {
            formatParagraphs(named: "Typing") {
                if $0.indent > 0 { $0.indent -= 1 } else { $0.list = nil }
            }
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
        var pending = textFormat
        pending.link = nil
        if pending != inheritedFormat {
            pendingFormat = pending
            notify(.selectionChanged)
        }
    }

    /// Adds spaces around content that was just inserted. The cursor ends up after them.
    private static func add(_ spaces: (before: String, after: String), around cursor: inout Range<Int>, startingAt start: Int, in document: inout RichDocument) {
        // The end first, so that the start stays right.
        for (space, position) in [(spaces.after, cursor.upperBound), (spaces.before, start)] where !space.isEmpty {
            let format = document.paragraphs(touching: position..<position)[0].paragraph.format
            let content = RichDocument.paragraphs(from: space, format: format, textFormat: document.textFormat(at: position))
            document.replace(position..<position, with: content.map { .paragraph($0) })
            cursor = Range(at: cursor.upperBound + space.utf16.count)
        }
    }

    /// Deleting backward at the start of a list item or indented paragraph removes that first.
    private func deletingRemovesFormat(_ direction: Direction, _ unit: TextUnit) -> Bool {
        let item = selectedParagraphs[0], format = item.paragraph.format
        return selection.isEmpty && direction == .backward && unit == .character && selection.lowerBound == item.start
            && (format.list != nil || format.indent > 0)
    }

    private func delete(_ direction: Direction, _ unit: TextUnit, closingGap: Bool) {
        if deletingRemovesFormat(direction, unit) {
            formatParagraphs(named: "Delete") {
                if $0.list != nil { $0.list = nil } else { $0.indent -= 1 }
            }
            return
        }
        var range = selection.isEmpty ? navigator.neighbor(unit, direction, from: selection.lowerBound) : selection
        if closingGap, !selection.isEmpty { range = document.closingGap(around: range) }
        let format = directFormat
        commit(named: "Delete") { document, cursor in
            document.replace(range, with: [])
            cursor = Range(at: range.lowerBound)
        }
        // Text typed in place of deleted text keeps its look.
        if format != inheritedFormat { pendingFormat = format }
    }

    private static func change(_ letterCase: LetterCase, in range: Range<Int>, of document: inout RichDocument) {
        // Work from the end, because changing case can change the length of text.
        for item in document.paragraphs(touching: range).reversed() {
            let local = max(range.lowerBound - item.start, 0)..<max(min(range.upperBound, item.end) - item.start, 0)
            var startsWord = true
            document.updateParagraph(at: item.location) { paragraph in
                paragraph.transform(local) { run in
                    switch letterCase {
                    case .lowercase: run.text = run.text.localizedLowercase
                    case .uppercase: run.text = run.text.localizedUppercase
                    case .titleCase:
                        run.text = run.text.reduce(into: "") { result, character in
                            result += startsWord ? character.uppercased() : character.lowercased()
                            startsWord = !(character.isLetter || character.isNumber || character == "'" || character == "’")
                        }
                    }
                }
            }
        }
    }

    private func formatParagraphs(named name: String, _ change: (inout ParagraphFormat) -> Void) {
        let items = selectedParagraphs
        commit(named: name) { document, _ in
            for item in items { document.updateParagraph(at: item.location) { change(&$0.format) } }
        }
    }

    // MARK: Tables

    private func insertTable(rows: Int, columns: Int) {
        let limit = 1...Table.maximumInsertSize
        let table = Table(rows: min(max(rows, limit.lowerBound), limit.upperBound), columns: min(max(columns, limit.lowerBound), limit.upperBound))
        let selection = selection
        commit(named: "Insert Table") { document, cursor in
            document.replace(selection, with: [.table(table)])
            let first = document.paragraphs.first { $0.location.isInTable && $0.start >= selection.lowerBound }
            cursor = Range(at: first?.start ?? selection.lowerBound)
        }
    }

    private func editTable(_ command: EditorCommand) {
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

    // MARK: Undo

    /// Makes one undo step of all commands that run inside, or none if they change nothing. Without a
    /// name, it gets the one of the last command. `undo` and `redo` do not belong inside.
    public func performAsOneStep(named name: String? = nil, _ commands: () -> Void) {
        guard step == nil else { return commands() }
        finishInput?(.command)
        let before = (document: document, selection: selection)
        step = (false, "")
        commands()
        let finished = step
        step = nil
        if let finished, finished.needsUndo, document != before.document {
            registerUndo(to: before.document, before.selection, named: name ?? finished.name)
        }
    }

    private func commit(named name: String, joinsTyping: Bool = false, _ change: (inout RichDocument, inout Range<Int>) -> Void) {
        let before = (document: document, selection: selection)
        // Work on a copy, so that a change can still read the session's current document.
        var changed = document
        var cursor = selection
        change(&changed, &cursor)
        document = changed
        selection = document.clamped(cursor)
        pendingFormat = nil
        guard document != before.document else {
            if selection != before.selection { notify(.selectionChanged) }
            return
        }
        // A run of typing is one undo step.
        if joinsTyping && isTyping {
            // The step that is already there covers it.
        } else if step != nil {
            step = (true, name)
        } else {
            registerUndo(to: before.document, before.selection, named: name)
        }
        isTyping = joinsTyping
        notify(.contentChanged)
    }

    private func registerUndo(to document: RichDocument, _ selection: Range<Int>, named name: String) {
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { session in
            MainActor.assumeIsolated { session.restore(document, selection, named: name) }
        }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    private func restore(_ document: RichDocument, _ selection: Range<Int>, named name: String) {
        // Undo does not always come through `perform`. Text that is only on screen has to go first.
        finishInput?(.saving)
        registerUndo(to: self.document, self.selection, named: name)
        self.document = document
        self.selection = selection
        pendingFormat = nil
        isTyping = false
        notify(.contentChanged)
    }

    private func notify(_ event: Event) {
        for observer in observers { observer(event) }
    }
}

extension Range where Bound == Int {
    /// An empty range: a cursor.
    init(at position: Int) {
        self = position..<position
    }
}
