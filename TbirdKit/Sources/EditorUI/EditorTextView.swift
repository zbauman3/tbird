import AppKit
import EditorCore

/// A text view that never changes its own text. Every edit becomes an `EditorCommand`.
///
/// The one exception is text still being composed, such as an accent or Japanese input. It stays
/// in the view until it is finished, and then it is sent as a command.
final class EditorTextView: NSTextView {
    static let maximumTextWidth: CGFloat = 720

    let session: EditorSession
    /// Called to draw the document again after unfinished text is taken out.
    var restoreText: () -> Void = {}
    private(set) var isComposing = false
    private var isUnmarking = false
    var isApplyingChange = false

    /// Outside formats this view can paste and copy, besides rich and plain text.
    private let clipboardFormats: [DocumentConverter]

    init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        self.session = session
        self.clipboardFormats = clipboardFormats
        let storage = NSTextStorage()
        let layoutManager = EditorLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        self.storage = storage
        super.init(frame: .zero, textContainer: container)
        allowsUndo = false
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        isRichText = true
        usesFontPanel = false
        // Only the background changes, so selected text still shows its own color.
        selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        usesRuler = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = NSSize(width: 24, height: 24)
        loadWritingSettings()
        registerForDraggedTypes(acceptableDragTypes)
    }

    /// Keeps the storage alive, because a layout manager does not own it.
    private let storage: NSTextStorage

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Keeps lines at a comfortable length in wide windows.
    override func setFrameSize(_ newSize: NSSize) {
        let inset = max(24, (newSize.width - Self.maximumTextWidth) / 2)
        if inset != textContainerInset.width { textContainerInset = NSSize(width: inset, height: 24) }
        super.setFrameSize(newSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if textStorage?.length == 0 { (layoutManager as? EditorLayoutManager)?.drawLastLineMarker(at: textContainerOrigin) }
    }

    // MARK: Selection

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !isApplyingChange, !isComposing else { return }
        let selected = selectedRanges.map(\.rangeValue)
        let start = selected.map(\.location).min() ?? 0
        let end = selected.map { NSMaxRange($0) }.max() ?? 0
        session.perform(.select(start..<end))
    }

    // MARK: Editing

    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        if isComposing { return true }
        guard !isApplyingChange, let replacementStrings else { return false }
        // Replacing every match at once is a single undo step.
        session.performAsOneStep {
            // Work from the end so earlier ranges stay correct.
            for (range, text) in zip(affectedRanges.map(\.rangeValue), replacementStrings).reversed() {
                let range = range.location..<NSMaxRange(range)
                if range != session.selection {
                    session.perform(.replaceText(range, with: text))
                } else if text.isEmpty {
                    if !range.isEmpty { session.perform(.delete(.backward, .character)) }
                } else {
                    session.perform(.insertText(text))
                }
            }
        }
        return false
    }

    override func insertNewline(_ sender: Any?) {
        apply(assistant.changes(toLastWordOf: textBeforeCursor))
        session.perform(.insertParagraph)
    }
    override func insertLineBreak(_ sender: Any?) { session.perform(.insertParagraph) }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { session.perform(.insertParagraph) }
    override func deleteBackward(_ sender: Any?) { whileTyping { session.perform(.delete(.backward, .character, closingGap: hasSelectedByWord)) } }
    override func deleteForward(_ sender: Any?) { whileTyping { session.perform(.delete(.forward, .character, closingGap: hasSelectedByWord)) } }
    // The window would undo without the session, while text can still be unfinished.
    @objc func undo(_ sender: Any?) { session.perform(.undo) }
    @objc func redo(_ sender: Any?) { session.perform(.redo) }
    override func delete(_ sender: Any?) { if !session.selection.isEmpty { deleteBackward(sender) } }

    override func insertTab(_ sender: Any?) {
        if session.perform(.moveToCell(.forward)) { return }
        if isAtListItemStart { session.perform(.formatParagraphs(.indent(by: 1))) } else { session.perform(.insertText("\t")) }
    }

    override func insertBacktab(_ sender: Any?) {
        if session.perform(.moveToCell(.backward)) { return }
        session.perform(.formatParagraphs(.indent(by: -1)))
    }

    private var isAtListItemStart: Bool {
        let paragraphs = session.selectedParagraphs
        return paragraphs[0].paragraph.format.list != nil
            && (paragraphs.count > 1 || session.selection.lowerBound == paragraphs[0].start)
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        let address = (link as? URL)?.absoluteString ?? link as? String ?? ""
        if let position = session.document.position(ofLink: address) {
            session.perform(.select(position..<position))
        } else if LinkAddress.completed(address) == address, !address.hasPrefix("#") {
            super.clicked(onLink: link, at: charIndex)
        } else {
            NSSound.beep()
        }
    }

    // MARK: Writing help

    static var settings = UserDefaults.standard
    private var isLoadingSettings = false
    /// The last word that was fixed. If it comes back, the user undid the fix, so it is kept.
    private var lastFix: (position: Int, original: String)?

    override var isContinuousSpellCheckingEnabled: Bool { didSet { save(isContinuousSpellCheckingEnabled, "CheckSpelling") } }
    override var isGrammarCheckingEnabled: Bool { didSet { save(isGrammarCheckingEnabled, "CheckGrammar") } }
    override var isAutomaticSpellingCorrectionEnabled: Bool { didSet { save(isAutomaticSpellingCorrectionEnabled, "CorrectSpelling") } }
    override var isAutomaticQuoteSubstitutionEnabled: Bool { didSet { save(isAutomaticQuoteSubstitutionEnabled, "SmartQuotes") } }
    override var isAutomaticDashSubstitutionEnabled: Bool { didSet { save(isAutomaticDashSubstitutionEnabled, "SmartDashes") } }
    override var isAutomaticTextReplacementEnabled: Bool { didSet { save(isAutomaticTextReplacementEnabled, "TextReplacement") } }
    override var smartInsertDeleteEnabled: Bool { didSet { save(smartInsertDeleteEnabled, "SmartCopyPaste") } }
    override var isAutomaticLinkDetectionEnabled: Bool { didSet { save(isAutomaticLinkDetectionEnabled, "SmartLinks") } }

    private func save(_ value: Bool, _ key: String) {
        if !isLoadingSettings { Self.settings.set(value, forKey: key) }
    }

    /// Uses the choices made in the Edit menu, or else the ones in System Settings.
    private func loadWritingSettings() {
        func value(_ key: String, _ standard: Bool) -> Bool { Self.settings.object(forKey: key) as? Bool ?? standard }
        isLoadingSettings = true
        defer { isLoadingSettings = false }
        isContinuousSpellCheckingEnabled = value("CheckSpelling", true)
        isGrammarCheckingEnabled = value("CheckGrammar", true)
        isAutomaticSpellingCorrectionEnabled = value("CorrectSpelling", NSSpellChecker.isAutomaticSpellingCorrectionEnabled)
        isAutomaticQuoteSubstitutionEnabled = value("SmartQuotes", NSSpellChecker.isAutomaticQuoteSubstitutionEnabled)
        isAutomaticDashSubstitutionEnabled = value("SmartDashes", NSSpellChecker.isAutomaticDashSubstitutionEnabled)
        isAutomaticTextReplacementEnabled = value("TextReplacement", NSSpellChecker.isAutomaticTextReplacementEnabled)
        isAutomaticLinkDetectionEnabled = value("SmartLinks", true)
        smartInsertDeleteEnabled = value("SmartCopyPaste", true)
    }

    /// Picks up settings changed in another window.
    override func becomeFirstResponder() -> Bool {
        loadWritingSettings()
        return super.becomeFirstResponder()
    }

    // The system checks spelling where someone types, and leaves the word at the cursor alone until it
    // is finished. It does not notice other changes, such as voice commands, replacing, and undo, so
    // those are checked here.

    private var isTypingText = false
    private var spellingCheck: Task<Void, Never>?
    /// Where `checkMarkedParagraphs` waits for results.
    private var checkedRanges: [NSRange] = []

    private func whileTyping(_ change: () -> Void) {
        isTypingText = true
        defer { isTypingText = false }
        change()
    }

    /// Checks the paragraphs of a change again, soon after the last change.
    func recheckSpelling(around change: NSRange) {
        guard !isTypingText, !isComposing, let layoutManager, isContinuousSpellCheckingEnabled || isGrammarCheckingEnabled else { return }
        // Marked in the text, so that the ranges stay right while more changes come in.
        layoutManager.addTemporaryAttribute(.needsSpellingCheck, value: true, forCharacterRange: (string as NSString).paragraphRange(for: change))
        spellingCheck?.cancel()
        spellingCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { self?.checkMarkedParagraphs() }
        }
    }

    private func checkMarkedParagraphs() {
        guard let layoutManager else { return }
        let all = NSRange(location: 0, length: (string as NSString).length)
        var ranges: [NSRange] = [], position = 0
        while position < all.length {
            var range = NSRange()
            if layoutManager.temporaryAttribute(.needsSpellingCheck, atCharacterIndex: position, longestEffectiveRange: &range, in: all) != nil { ranges.append(range) }
            position = NSMaxRange(range)
        }
        layoutManager.removeTemporaryAttribute(.needsSpellingCheck, forCharacterRange: all)
        var types: NSTextCheckingResult.CheckingType = []
        if isContinuousSpellCheckingEnabled { types.insert(.spelling) }
        if isGrammarCheckingEnabled { types.insert(.grammar) }
        for range in ranges {
            // A corrected word can keep the mark on the letters that did not change.
            layoutManager.removeTemporaryAttribute(.spellingState, forCharacterRange: range)
            checkedRanges.append(range)
            checkText(in: range, types: types.rawValue)
        }
    }

    /// The system checks only the changed letters, so it may clear a part of a marked word. Then the
    /// rest of that mark has to stay.
    override func setSpellingState(_ value: Int, range charRange: NSRange) {
        var range = charRange
        let all = NSRange(location: 0, length: (string as NSString).length)
        if value == 0, range.location > 0, range.length > 0, NSMaxRange(range) <= all.length {
            var mark = NSRange()
            let state = layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: range.location, longestEffectiveRange: &mark, in: all)
            if state as? Int ?? 0 != 0, mark.location < range.location {
                let end = NSMaxRange(range)
                range.location = min(NSMaxRange(mark), end)
                range.length = end - range.location
            }
        }
        if range.length > 0 || charRange.length == 0 { super.setSpellingState(value, range: range) }
    }

    /// The system marks mistakes. `TypingAssistant` makes the changes, as commands.
    override func handleTextCheckingResults(
        _ results: [NSTextCheckingResult], forRange range: NSRange, types: NSTextCheckingTypes,
        options: [NSSpellChecker.OptionKey: Any] = [:], orthography: NSOrthography, wordCount: Int
    ) {
        let marks: NSTextCheckingResult.CheckingType = [.spelling, .grammar, .orthography]
        super.handleTextCheckingResults(
            results.filter { marks.contains($0.resultType) }, forRange: range, types: types,
            options: options, orthography: orthography, wordCount: wordCount
        )
        // The system leaves out the word at the cursor, but here nobody is in the middle of typing it.
        if let index = checkedRanges.firstIndex(of: range) {
            checkedRanges.remove(at: index)
            let length = (string as NSString).length
            for result in results where result.resultType == .spelling && NSMaxRange(result.range) <= length {
                setSpellingState(NSAttributedString.SpellingState.spelling.rawValue, range: result.range)
            }
        }
    }

    private var assistant: TypingAssistant {
        let checker = NSSpellChecker.shared
        let locale = Locale.current as NSLocale
        return TypingAssistant(
            options: .init(
                spelling: isAutomaticSpellingCorrectionEnabled, capitals: NSSpellChecker.isAutomaticCapitalizationEnabled,
                quotes: isAutomaticQuoteSubstitutionEnabled, dashes: isAutomaticDashSubstitutionEnabled,
                shortcuts: isAutomaticTextReplacementEnabled, periods: NSSpellChecker.isAutomaticPeriodSubstitutionEnabled,
                links: isAutomaticLinkDetectionEnabled
            ),
            quotes: [
                (locale.quotationBeginDelimiter, locale.quotationEndDelimiter),
                (locale.alternateQuotationBeginDelimiter, locale.alternateQuotationEndDelimiter),
            ],
            shortcuts: { checker.userReplacementsDictionary },
            correction: { [tag = spellCheckerDocumentTag] word in
                checker.correction(
                    forWordRange: NSRange(location: 0, length: word.utf16.count), in: word,
                    language: checker.language(), inSpellDocumentWithTag: tag
                )
            }
        )
    }

    private var textBeforeCursor: String {
        let item = session.selectedParagraphs[0]
        return (item.paragraph.text as NSString).substring(to: max(session.selection.lowerBound - item.start, 0))
    }

    private func apply(_ changes: [TypingAssistant.Change]) {
        let start = session.selectedParagraphs[0].start
        for change in changes {
            switch change {
            case .replace(let range, let text):
                let range = range.lowerBound + start..<range.upperBound + start
                let original = (string as NSString).substring(with: NSRange(range))
                if let lastFix, lastFix == (range.lowerBound, original) { continue }
                guard session.document.linkRange(at: range.lowerBound + 1) == nil else { continue }
                lastFix = (range.lowerBound, original)
                session.perform(.replaceText(range, with: text))
            case .link(let range, let address):
                let range = range.lowerBound + start..<range.upperBound + start
                if session.document.linkRange(at: range.lowerBound + 1) == nil { session.perform(.addLink(address, to: range)) }
            }
        }
    }

    // MARK: Font and color panels

    override func changeFont(_ sender: Any?) {
        guard let manager = sender as? NSFontManager, let old = typingAttributes[.font] as? NSFont else { return }
        applyFont(manager.convert(old), insteadOf: old)
    }

    /// Changes only what differs, so that the rest of a mixed selection stays as it is.
    func applyFont(_ new: NSFont, insteadOf old: NSFont) {
        let isItalic = new.fontDescriptor.symbolicTraits.contains(.italic)
        session.performAsOneStep(named: "Font") {
            if new.familyName != old.familyName { session.perform(.formatText(.fontName(new.familyName))) }
            if new.pointSize != old.pointSize { session.perform(.formatText(.fontSize(new.pointSize))) }
            if new.documentWeight != old.documentWeight {
                let isBold = new.documentWeight == .bold
                session.perform(.formatText(.bold(isBold)))
                session.perform(.formatText(.fontWeight(isBold ? nil : new.documentWeight)))
            }
            if isItalic != old.fontDescriptor.symbolicTraits.contains(.italic) { session.perform(.formatText(.italic(isItalic))) }
        }
    }

    /// Leaves out the panel's text effects, which tbird has its own commands for.
    @objc func validModesForFontPanel(_ fontPanel: NSFontPanel) -> NSFontPanel.ModeMask { [.face, .size, .collection] }

    override func changeColor(_ sender: Any?) {
        guard let color = (sender as? NSColorPanel)?.color.usingColorSpace(.sRGB) else { return }
        session.perform(.formatText(.color(DocumentColor(
            red: color.redComponent, green: color.greenComponent, blue: color.blueComponent
        ))))
    }

    override func changeAttributes(_ sender: Any?) {}

    // MARK: Clipboard and dragging

    private static let contentType = NSPasteboard.PasteboardType("com.zbauman3.tbird.content")

    private static func type(_ format: DocumentConverter) -> NSPasteboard.PasteboardType { .init(format.typeIdentifier) }

    // Smart Copy/Paste keeps one space between words when whole words are cut and pasted. As
    // everywhere on the Mac, it is for words selected by double-clicking, and not letter by letter.

    /// What the system calls the mark that whole words carry on the clipboard. Other apps use it, too.
    static let wholeWords = NSPasteboard.PasteboardType("NeXT smart paste pasteboard type")

    private var hasSelectedByWord: Bool { smartInsertDeleteEnabled && selectionGranularity == .selectByWord }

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

    private func needsSpaces(_ pasteboard: NSPasteboard) -> Bool {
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

    @objc func copyWithoutFormatting(_ sender: Any?) {
        if !copyPlainText(to: .general) { NSSound.beep() }
    }

    /// "Paste and Match Style". The system's version stays off, because of how this view edits.
    override func pasteAsPlainText(_ sender: Any?) {
        if !pastePlainText(from: .general, matchingDestination: true) { NSSound.beep() }
    }

    @objc func pasteWithoutFormatting(_ sender: Any?) {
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
        case #selector(copyWithoutFormatting(_:)): return !session.selection.isEmpty
        case #selector(pasteWithoutFormatting(_:)), #selector(pasteAsPlainText(_:)):
            return NSPasteboard.general.availableType(from: [.string]) != nil
        default: return super.validateUserInterfaceItem(item)
        }
    }

    /// The system does not offer this view as a place to drop text by itself.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { readablePasteboardTypes }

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

    // MARK: Composing

    /// Marks the part of unfinished text that is only an inline suggestion from the system.
    private static let completion = NSAttributedString.Key("NSTextCompletion")

    /// Unfinished text, and what it stands in for.
    ///
    /// An inline suggestion temporarily replaces the start of the word, which is already in the
    /// document, with the whole suggested word. So `range` can hold text, and `text` leaves out the
    /// suggested letters, because nobody typed those.
    private struct Composition {
        /// In the document, which does not change until the text is finished.
        var range: Range<Int>
        var text = ""
        var isSuggestion = false
        /// Speech that is not finished. Like a suggestion, it goes away as soon as anything else happens.
        var isSpeech = false
    }

    private var composition: Composition?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard !isUnmarking else {
            return super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }
        let replacesText = replacementRange.location != NSNotFound
        let marked = string as? NSAttributedString ?? NSAttributedString(string: string as? String ?? "")
        // The system clears old suggestions as each letter is typed, even when there are none.
        if !isComposing, marked.length == 0, !replacesText || replacementRange.length == 0 { return }

        var current = composition ?? Composition(
            range: replacesText ? replacementRange.location..<NSMaxRange(replacementRange) : session.selection
        )
        if marked.length == 0, current.isSuggestion { return unmarkText() }
        current.text = ""
        marked.enumerateAttribute(Self.completion, in: NSRange(location: 0, length: marked.length)) { value, range, _ in
            if value == nil {
                current.text += (marked.string as NSString).substring(with: range)
            } else {
                current.isSuggestion = true
            }
        }
        composition = current
        isComposing = true
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        if !hasMarkedText() {
            isComposing = false
            composition = nil
            restoreText()
        }
    }

    /// Shows words at the cursor while they are being spoken. They are not part of the document, so
    /// they are not saved or undone. `nil` takes them away.
    func showSpeech(_ text: String?) {
        guard let text, !text.isEmpty else {
            if composition?.isSpeech == true { unmarkText() }
            return
        }
        // Someone may be typing an accent.
        guard composition == nil || composition?.isSpeech == true else { return }
        composition = Composition(range: composition?.range ?? session.selection, isSuggestion: true, isSpeech: true)
        isComposing = true
        super.setMarkedText(text, selectedRange: NSRange(location: (text as NSString).length, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        // The system uses the color and the underline of normal composing, whatever the text has.
        textStorage?.addAttributes([.foregroundColor: NSColor.secondaryLabelColor, .underlineStyle: 0], range: markedRange())
        scrollRangeToVisible(selectedRange())
    }

    /// Keys such as the arrows act on the document, and not on words that are not in it.
    override func doCommand(by selector: Selector) {
        showSpeech(nil)
        super.doCommand(by: selector)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        // Text that arrives beside a suggestion, such as an emoji, does not replace what was typed.
        if !isUnmarking, composition?.isSuggestion == true { unmarkText() }
        if isComposing, !isUnmarking {
            finishComposing(with: (string as? NSAttributedString)?.string ?? string as? String ?? "")
        } else {
            whileTyping { super.insertText(string, replacementRange: replacementRange) }
            // Only single typed characters. Longer text, such as a paste or dictation, is left alone.
            if !isUnmarking, (string as? String ?? (string as? NSAttributedString)?.string)?.count == 1 {
                apply(assistant.changes(afterTyping: textBeforeCursor))
            }
        }
    }

    override func unmarkText() {
        guard let composition, !isUnmarking else { return super.unmarkText() }
        finishComposing(with: composition.text)
    }

    /// Sends typed letters to the document before something else uses it.
    func finishInput(for deadline: EditorSession.InputDeadline) {
        guard let composition, !isUnmarking else { return }
        // Saving happens on its own at any time, so it must not cut off an accent or Japanese input.
        if deadline == .command || composition.isSuggestion { unmarkText() }
    }

    private func finishComposing(with text: String) {
        let range = composition?.range ?? session.selection
        // The system inserts the unfinished text from inside this call. Let it, so that it stops
        // treating the text as unfinished, and then put the document's own text back.
        isUnmarking = true
        super.unmarkText()
        isUnmarking = false
        isComposing = false
        composition = nil
        restoreText()

        let old = (string as NSString).substring(with: NSRange(range))
        guard text != old else { return }
        if range == session.selection {
            if !text.isEmpty { session.perform(.insertText(text)) }
        } else if text.hasPrefix(old), session.selection == range.upperBound..<range.upperBound {
            // Only the new letters are typing, so they join the same undo step.
            session.perform(.insertText(String(text.dropFirst(old.count))))
        } else {
            session.perform(.replaceText(range, with: text))
        }
    }

    // MARK: Checkboxes

    override func mouseDown(with event: NSEvent) {
        showSpeech(nil)
        let point = convert(event.locationInWindow, from: nil)
        if let edge = tableEdge(at: point) {
            resize(edge, from: event)
        } else if let position = checkbox(at: point) {
            session.perform(.select(position..<position))
            session.perform(.toggleChecked)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        switch tableEdge(at: convert(event.locationInWindow, from: nil))?.kind {
        case .column: NSCursor.columnResize.set()
        case .row: NSCursor.rowResize.set()
        case nil: super.mouseMoved(with: event)
        }
    }

    /// Adds the table commands to the usual menu when the click is inside a table.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        guard session.selectedCells != nil, let menu, !menu.items.contains(where: { $0.title == "Table" }) else { return menu }
        let item = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
        item.submenu = CommandMenus.table()
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    // MARK: Resizing tables

    struct TableEdge {
        enum Kind { case row, column }
        let kind: Kind
        /// The start of a paragraph in the cell before the edge.
        let position: Int
        let row: Int
        let column: Int
        /// The cell before the edge, in view coordinates.
        let cell: NSRect
    }

    /// The edge between two columns, or below a row, that is close enough to a point to drag.
    func tableEdge(at point: NSPoint) -> TableEdge? {
        let reach: CGFloat = 3
        // Look a little to each side, because an edge belongs to the cells beside it.
        for offset in [NSPoint(x: -reach, y: 0), NSPoint(x: 0, y: -reach), .zero] {
            let probe = NSPoint(x: point.x + offset.x, y: point.y + offset.y)
            guard let (rect, item, row, column) = cell(at: probe),
                  let table = session.document.table(at: item.location.block) else { continue }
            if abs(point.x - rect.maxX) <= reach, column < table.columnCount - 1 {
                return TableEdge(kind: .column, position: item.start, row: row, column: column, cell: rect)
            }
            if abs(point.y - rect.maxY) <= reach {
                return TableEdge(kind: .row, position: item.start, row: row, column: column, cell: rect)
            }
        }
        return nil
    }

    private func cell(at point: NSPoint) -> (NSRect, LocatedParagraph, row: Int, column: Int)? {
        // Unfinished text is only on screen, so positions there do not match the document.
        guard !isComposing, let layoutManager, let textContainer, storage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let inside = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: inside, in: textContainer)
        let character = min(layoutManager.characterIndexForGlyph(at: glyph), storage.length - 1)
        let block = session.document.paragraphs(touching: character..<character)[0].location.block
        guard session.document.table(at: block) != nil else { return nil }
        // The nearest character can be in a neighboring cell, so compare the cells' own rectangles.
        for item in session.document.paragraphs {
            guard case .cell(block, let row, let column, 0) = item.location else { continue }
            let style = storage.attribute(.paragraphStyle, at: item.start, effectiveRange: nil) as? NSParagraphStyle
            guard let textBlock = style?.textBlocks.first else { continue }
            let range = layoutManager.glyphRange(
                forCharacterRange: storage.range(of: textBlock, at: item.start), actualCharacterRange: nil
            )
            let rect = layoutManager.boundsRect(for: textBlock, glyphRange: range).offsetBy(dx: origin.x, dy: origin.y)
            if rect.contains(point) { return (rect, item, row, column) }
        }
        return nil
    }

    /// Shows a line while dragging, then resizes the table once, so it is one undo step.
    private func resize(_ edge: TableEdge, from event: NSEvent) {
        guard let window else { return }
        let guide = NSBox()
        guide.boxType = .custom
        guide.borderWidth = 0
        guide.fillColor = .controlAccentColor
        addSubview(guide)
        defer { guide.removeFromSuperview() }
        var distance: CGFloat = 0
        let start = convert(event.locationInWindow, from: nil)
        var next: NSEvent? = event
        while let current = next, current.type != .leftMouseUp {
            let point = convert(current.locationInWindow, from: nil)
            switch edge.kind {
            case .column:
                distance = max(point.x - start.x, 24 - edge.cell.width)
                guide.frame = NSRect(x: edge.cell.maxX + distance - 1, y: visibleRect.minY, width: 2, height: visibleRect.height)
            case .row:
                distance = max(point.y - start.y, 12 - edge.cell.height)
                guide.frame = NSRect(x: visibleRect.minX, y: edge.cell.maxY + distance - 1, width: visibleRect.width, height: 2)
            }
            next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp])
        }
        if abs(distance) >= 1 { resize(edge, by: distance) }
    }

    func resize(_ edge: TableEdge, by distance: CGFloat) {
        session.perform(.select(edge.position..<edge.position))
        guard let cells = session.selectedCells, let table = session.document.table(at: cells.block) else { return }
        switch edge.kind {
        case .column:
            var widths = table.columnWidths
            let total = widths[edge.column] + widths[edge.column + 1]
            let change = distance / edge.cell.width * widths[edge.column]
            let smallest = min(0.04, total / 2)
            widths[edge.column] = min(max(widths[edge.column] + change, smallest), total - smallest)
            widths[edge.column + 1] = total - widths[edge.column]
            session.perform(.setTableColumnWidths(widths))
        case .row:
            let format = table.rows[edge.row][edge.column].format
            let content = edge.cell.height + distance - 2 * (format.padding + format.borderWidth)
            session.perform(.setTableRowHeight(max(content, 0)))
        }
    }

    // MARK: Finding checkboxes

    /// The start of the checklist item whose checkbox is at a point.
    private func checkbox(at point: NSPoint) -> Int? {
        guard !isComposing, let layoutManager = layoutManager as? EditorLayoutManager else { return nil }
        let position = characterIndexForInsertion(at: point)
        let item = session.document.paragraphs(touching: position..<position)[0]
        guard item.paragraph.format.list?.kind == .checklist, let rect = layoutManager.markerRect(forParagraphAt: item.start) else { return nil }
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).contains(point) ? item.start : nil
    }
}

private extension NSAttributedString.Key {
    static let needsSpellingCheck = NSAttributedString.Key("TbirdNeedsSpellingCheck")
}
