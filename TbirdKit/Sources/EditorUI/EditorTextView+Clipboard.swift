import AppKit
import EditorCore

/// Copy, paste, and drag and drop, in tbird's own format and in outside formats.
extension EditorTextView {
    static let contentType = NSPasteboard.PasteboardType("com.zbauman3.tbird.content")

    static func type(_ format: DocumentConverter) -> NSPasteboard.PasteboardType { .init(format.typeIdentifier) }

    // Smart Copy/Paste keeps one space between words when whole words are cut and pasted. As
    // everywhere on the Mac, it is for words selected by double-clicking, and not letter by letter.

    /// What the system calls the mark that whole words carry on the clipboard. Other apps use it, too.
    static let wholeWords = NSPasteboard.PasteboardType("NeXT smart paste pasteboard type")

    var hasSelectedByWord: Bool { smartInsertDeleteEnabled && selectionGranularity == .selectByWord }

    /// `byWord` says that the selection was made in whole words, even if not with the mouse.
    @discardableResult
    func copySelection(to pasteboard: NSPasteboard, byWord: Bool) -> Bool {
        guard !session.selection.isEmpty, writeSelection(to: pasteboard, types: writablePasteboardTypes) else { return false }
        if byWord, session.document.hasWholeWords(in: session.selection) {
            pasteboard.addTypes([Self.wholeWords], owner: nil)
            pasteboard.setData(Data(), forType: Self.wholeWords)
        }
        return true
    }

    @discardableResult
    func cutSelection(to pasteboard: NSPasteboard, byWord: Bool) -> Bool {
        copySelection(to: pasteboard, byWord: byWord) && session.perform(.delete(.backward, .character, closingGap: byWord && smartInsertDeleteEnabled))
    }

    override func copy(_ sender: Any?) { copySelection(to: .general, byWord: hasSelectedByWord) }
    override func cut(_ sender: Any?) { cutSelection(to: .general, byWord: hasSelectedByWord) }

    func needsSpaces(_ pasteboard: NSPasteboard) -> Bool {
        smartInsertDeleteEnabled && pasteboard.types?.contains(Self.wholeWords) == true
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.contentType, .rtf] + clipboardFormats.filter { $0.write != nil }.map(Self.type) + [.string]
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.contentType, .rtf] + clipboardFormats.filter { $0.read != nil }.map(Self.type) + [.string]
    }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == .string { return pasteboard.setString(session.selectedText, forType: .string) }
        let content = session.document.content(in: session.selection)
        let data = if type == Self.contentType {
            try? DocumentFile.data(for: content)
        } else if let write = clipboardFormats.first(where: { Self.type($0) == type })?.write {
            try? write(content)
        } else {
            RichTextFile.data(for: content)
        }
        return data.map { pasteboard.setData($0, forType: type) } ?? false
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == Self.contentType {
            guard let data = pasteboard.data(forType: type), let content = try? DocumentFile.document(from: data) else { return false }
            return session.perform(.insertContent(content, addingSpaces: needsSpaces(pasteboard)))
        }
        if type == .rtf {
            guard let data = pasteboard.data(forType: type), let text = NSAttributedString(rtf: data, documentAttributes: nil) else { return false }
            return session.perform(.insertContent(RichTextFile.document(from: text).document, addingSpaces: needsSpaces(pasteboard)))
        }
        if let read = clipboardFormats.first(where: { Self.type($0) == type })?.read,
           let data = pasteboard.data(forType: type), let imported = try? read(data), imported.document != RichDocument() {
            return session.perform(.insertContent(imported.document, addingSpaces: needsSpaces(pasteboard)))
        }
        return pastePlainText(from: pasteboard, matchingDestination: true)
    }

    @discardableResult
    func copyPlainText(to pasteboard: NSPasteboard) -> Bool {
        guard !session.selection.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(session.selectedText, forType: .string)
    }

    @discardableResult
    func pastePlainText(from pasteboard: NSPasteboard, matchingDestination: Bool) -> Bool {
        guard let text = pasteboard.string(forType: .string) else { return false }
        return session.perform(.insertPlainText(text, matchingDestination: matchingDestination, addingSpaces: needsSpaces(pasteboard)))
    }

    @objc func copyWithoutStyles(_ sender: Any?) {
        if !copyPlainText(to: .general) { NSSound.beep() }
    }

    /// "Paste and Match Style". The system's version stays off, because of how this view edits.
    override func pasteAsPlainText(_ sender: Any?) {
        if !pastePlainText(from: .general, matchingDestination: true) { NSSound.beep() }
    }

    @objc func pasteWithoutStyles(_ sender: Any?) {
        if !pastePlainText(from: .general, matchingDestination: false) { NSSound.beep() }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)):
            (item as? NSMenuItem)?.title = session.undoManager.undoMenuItemTitle
            return session.canPerform(.undo)
        case #selector(redo(_:)):
            (item as? NSMenuItem)?.title = session.undoManager.redoMenuItemTitle
            return session.canPerform(.redo)
        case #selector(copyWithoutStyles(_:)): return !session.selection.isEmpty
        case #selector(pasteWithoutStyles(_:)), #selector(pasteAsPlainText(_:)):
            return isEditable && NSPasteboard.general.availableType(from: [.string]) != nil
        default: return super.validateUserInterfaceItem(item)
        }
    }

    /// The system does not offer this view as a place to drop text by itself.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { isEditable ? readablePasteboardTypes : [] }

    override func updateDragTypeRegistration() { registerForDraggedTypes(acceptableDragTypes) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard sender.draggingSource as? NSTextView === self, sender.draggingSourceOperationMask.contains(.move) else {
            return super.performDragOperation(sender)
        }
        // Moving text inside one document is a single step, so one undo puts it back.
        let target = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        session.perform(.moveSelection(to: target))
        return true
    }
}
