import AppKit
import EditorCore

/// Spelling, grammar, and corrections while typing.
extension EditorTextView {
    // The system checks spelling where someone types, and leaves the word at the cursor alone until it
    // is finished. It does not notice other changes, such as voice commands, replacing, and undo, so
    // those are checked here.

    func whileTyping(_ change: () -> Void) {
        isTypingText = true
        defer { isTypingText = false }
        change()
    }

    /// Checks the paragraphs of some changes again, soon after the last change.
    func recheckSpelling(around changes: [NSRange]) {
        guard !changes.isEmpty, !isTypingText, !isComposing, let layoutManager, isContinuousSpellCheckingEnabled || isGrammarCheckingEnabled else { return }
        // Marked in the text, so that the ranges stay right while more changes come in.
        let text = string as NSString
        // Marking many places one by one takes far longer than checking what is between them.
        let places = changes.count < 20 ? changes : [changes.dropFirst().reduce(changes[0]) { $0.union($1) }]
        for change in places { layoutManager.addTemporaryAttribute(.needsSpellingCheck, value: true, forCharacterRange: text.paragraphRange(for: change)) }
        spellingCheck?.cancel()
        spellingCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { self?.checkMarkedParagraphs() }
        }
    }

    func checkMarkedParagraphs() {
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

    var assistant: TypingAssistant {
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

    var textBeforeCursor: String {
        let item = session.firstParagraph
        return (item.paragraph.text as NSString).substring(to: max(session.selection.lowerBound - item.start, 0))
    }

    /// A word that was fixed while typing.
    struct Fix: Equatable {
        let position: Int, original: String

        func isShown(in text: NSString) -> Bool {
            let range = NSRange(location: position, length: original.utf16.count)
            return NSMaxRange(range) <= text.length && text.substring(with: range) == original
        }
    }

    /// Call this after every change to the text.
    func noticeRejectedFix() {
        guard lastFix != nil, let text = textStorage?.mutableString else { return }
        if session.undoManager.isUndoing, let lastFix, lastFix.isShown(in: text) { rejectedFix = lastFix }
        if rejectedFix?.isShown(in: text) == false { rejectedFix = nil }
    }

    func apply(_ changes: [TypingAssistant.Change]) {
        let start = session.firstParagraph.start
        for change in changes {
            switch change {
            case .replace(let range, let text):
                let range = range.lowerBound + start..<range.upperBound + start
                let original = (string as NSString).substring(with: NSRange(range))
                let fix = Fix(position: range.lowerBound, original: original)
                guard fix != rejectedFix, session.document.linkRange(at: range.lowerBound + 1) == nil else { continue }
                lastFix = fix
                session.perform(.replaceText([TextReplacement(range, with: text)]))
            case .link(let range, let address):
                let range = range.lowerBound + start..<range.upperBound + start
                if session.document.linkRange(at: range.lowerBound + 1) == nil { session.perform(.addLink(address, to: range)) }
            }
        }
    }
}

private extension NSAttributedString.Key {
    static let needsSpellingCheck = NSAttributedString.Key("TbirdNeedsSpellingCheck")
}
