import AppKit
import EditorCore

/// A text view that never changes its own text. Every edit becomes an `EditorCommand`.
///
/// The one exception is text still being composed, such as an accent or Japanese input. It stays
/// in the view until it is finished, and then it is sent as a command.
final class EditorTextView: NSTextView {
    let session: EditorSession
    /// Called to draw a part of the document again after the unfinished text in its place is taken out.
    var restoreText: (Range<Int>) -> Void = { _ in }
    var isComposing = false
    var isApplyingChange = false

    /// Outside formats this view can paste and copy, besides rich and plain text.
    let clipboardFormats: [DocumentConverter]

    init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        self.session = session
        self.clipboardFormats = clipboardFormats
        let storage = NSTextStorage()
        let layoutManager = EditorLayoutManager()
        // With layout that skips ahead, the system only guesses how tall the text is, so scrolling stops at a bottom that
        // is not there. Characters that take more shapes than expected, such as "ﬁ", even make it crash or never finish.
        layoutManager.allowsNonContiguousLayout = false
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        self.storage = storage
        // The usual size of a new window. With no width, every letter would get a line of its own at first.
        super.init(frame: NSRect(x: 0, y: 0, width: 820, height: 620), textContainer: container)
        allowsUndo = false
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        isRichText = true
        isEditable = !session.isReadOnly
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
    let storage: NSTextStorage

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Keeps lines at a comfortable length in wide windows.
    override func setFrameSize(_ newSize: NSSize) {
        var newSize = newSize
        // While a window opens zoomed in, the scroll view sets the width from before zooming. Then the text
        // would be off center, or go past the edge.
        if let clipView = superview as? WritingAreaClipView, clipView.bounds.width > 0 { newSize.width = clipView.bounds.width }
        // When zoomed, the width of the same window can differ in its last digit each time. Taken for a new width,
        // that would lay out the whole text again and move the view, over and over.
        if abs(newSize.width - frame.width) < 0.01 { newSize.width = frame.width }
        // Lines wrap in other places in a narrower window, above what someone is reading, too.
        let place = newSize.width == frame.width ? nil : readingPlace
        let inset = max(24, (newSize.width - WritingArea.maximumTextWidth) / 2)
        if abs(inset - textContainerInset.width) > 0.01 { textContainerInset = NSSize(width: inset, height: 24) }
        super.setFrameSize(newSize)
        if let place { keep(place) }
    }

    /// The system scrolls once more when a resize ends, to about where the text was. `setFrameSize` already kept it in
    /// place, and at the start of a document that would take away the space above the first line.
    override func viewDidEndLiveResize() {
        guard let clip = enclosingScrollView?.contentView else { return super.viewDidEndLiveResize() }
        let place = clip.bounds.origin
        super.viewDidEndLiveResize()
        guard clip.bounds.origin != place else { return }
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: place, size: clip.bounds.size)).origin)
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if NSGraphicsContext.currentContextDrawingToScreen() { WritingArea.drawSurroundings(in: rect, width: bounds.width) }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if textStorage?.length == 0 { (layoutManager as? EditorLayoutManager)?.drawLastLineMarker(at: textContainerOrigin) }
    }

    // MARK: Selection

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        isSettingSelection = true
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        isSettingSelection = false
        guard !isApplyingChange, !isComposing else { return }
        let selected = selectedRanges.map(\.rangeValue)
        let start = selected.map(\.location).min() ?? 0
        let end = selected.map { NSMaxRange($0) }.max() ?? 0
        session.perform(.select(start..<end))
    }

    private var isSettingSelection = false

    /// With each selection, the system sets the look of the text before the cursor, even from another
    /// paragraph. An empty last line would jump to that look and back, so only the session's look counts.
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { super.typingAttributes }
        set { if !isSettingSelection || isApplyingChange { super.typingAttributes = newValue } }
    }

    // MARK: Editing

    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        if isMarking || isUnmarking { return true }
        guard !isApplyingChange, let replacementStrings else { return false }
        var replacements = zip(affectedRanges.map(\.rangeValue), replacementStrings).map { TextReplacement($0.location..<NSMaxRange($0), with: $1) }
        if isComposing {
            // From a menu or another app, which only know what is on screen.
            replacements = withoutUnfinishedText(replacements)
            finishInput(for: .command)
        }
        // The find bar replaces every match at once.
        guard let only = replacements.first, replacements.count == 1, only.range == session.selection else {
            session.perform(.replaceText(replacements))
            return false
        }
        if !only.text.isEmpty {
            session.perform(.insertText(only.text))
        } else if !only.range.isEmpty {
            session.perform(.delete(.backward, .character))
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

    private var isLoadingSettings = false

    override var isContinuousSpellCheckingEnabled: Bool { didSet { save(isContinuousSpellCheckingEnabled, "CheckSpelling") } }
    override var isGrammarCheckingEnabled: Bool { didSet { save(isGrammarCheckingEnabled, "CheckGrammar") } }
    override var isAutomaticSpellingCorrectionEnabled: Bool { didSet { save(isAutomaticSpellingCorrectionEnabled, "CorrectSpelling") } }
    override var isAutomaticQuoteSubstitutionEnabled: Bool { didSet { save(isAutomaticQuoteSubstitutionEnabled, "SmartQuotes") } }
    override var isAutomaticDashSubstitutionEnabled: Bool { didSet { save(isAutomaticDashSubstitutionEnabled, "SmartDashes") } }
    override var isAutomaticTextReplacementEnabled: Bool { didSet { save(isAutomaticTextReplacementEnabled, "TextReplacement") } }
    override var smartInsertDeleteEnabled: Bool { didSet { save(smartInsertDeleteEnabled, "SmartCopyPaste") } }
    override var isAutomaticLinkDetectionEnabled: Bool { didSet { save(isAutomaticLinkDetectionEnabled, "SmartLinks") } }

    private func save(_ value: Bool, _ key: String) {
        if !isLoadingSettings { EditorSettings.store.set(value, forKey: key) }
    }

    /// Uses the choices made in the Edit menu, or else the ones in System Settings.
    private func loadWritingSettings() {
        func value(_ key: String, _ standard: Bool) -> Bool { EditorSettings.store.object(forKey: key) as? Bool ?? standard }
        // Nobody can fix anything in a text that is only there to read.
        guard isEditable else { return }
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

    // MARK: Color panel

    override func changeColor(_ sender: Any?) {
        guard let color = (sender as? NSColorPanel)?.color.usingColorSpace(.sRGB) else { return }
        session.perform(.formatText(.color(DocumentColor(
            red: color.redComponent, green: color.greenComponent, blue: color.blueComponent
        ))))
    }

    override func changeAttributes(_ sender: Any?) {}

    // MARK: State of the extensions

    // Extensions cannot store anything. Only the file named here uses these.

    /// EditorTextView+Keys
    var interceptKey: (NSEvent) -> Bool = { _ in false }
    /// EditorTextView+Mouse
    var press: MousePress?
    /// EditorTextView+Composing
    var composition: Composition?
    /// How the system draws unfinished text, kept while speech has its own look.
    var usualMarkedTextAttributes: [NSAttributedString.Key: Any]??
    /// The system is changing the unfinished text itself.
    var isMarking = false, isUnmarking = false
    /// EditorTextView+Spelling
    var isTypingText = false
    var spellingCheck: Task<Void, Never>?
    var isSubstituting = false
    /// Right after a word that is only shown while someone chooses one.
    var shownCompletion: EditorSession.Moment?
    /// The last word that was fixed, before the fix.
    var lastFix: Fix?
    /// What came back when the user undid a fix. It is left alone for as long as it is there.
    var rejectedFix: Fix?
}
