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
        guard !changes.isEmpty, !isTypingText, let layoutManager, isContinuousSpellCheckingEnabled || isGrammarCheckingEnabled else { return }
        // Marked in the text, so that the ranges stay right while more changes come in.
        let text = string as NSString
        // Marking many places one by one takes far longer than checking what is between them.
        let places = changes.count < 20 ? changes : [changes.dropFirst().reduce(changes[0]) { $0.union($1) }]
        for change in places { layoutManager.addTemporaryAttribute(.needsSpellingCheck, value: true, forCharacterRange: text.paragraphRange(for: change)) }
        checkMarkedParagraphsSoon()
    }

    private func checkMarkedParagraphsSoon() {
        spellingCheck?.cancel()
        spellingCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { self?.checkMarkedParagraphs() }
        }
    }

    private func checkMarkedParagraphs() {
        // Spoken words that are not finished move the text, and are not checked themselves.
        guard !isComposing else { return checkMarkedParagraphsSoon() }
        guard let layoutManager else { return }
        let all = NSRange(location: 0, length: (string as NSString).length)
        var ranges: [NSRange] = [], position = 0
        while position < all.length {
            var range = NSRange()
            if layoutManager.temporaryAttribute(.needsSpellingCheck, atCharacterIndex: position, longestEffectiveRange: &range, in: all) != nil { ranges.append(range) }
            position = NSMaxRange(range)
        }
        var types: NSTextCheckingResult.CheckingType = []
        if isContinuousSpellCheckingEnabled { types.insert(.spelling) }
        if isGrammarCheckingEnabled { types.insert(.grammar) }
        let kinds = types.rawValue
        for range in ranges {
            let text = (string as NSString).substring(with: range)
            NSSpellChecker.shared.requestChecking(
                of: text, range: NSRange(location: 0, length: range.length), types: kinds, options: nil, inSpellDocumentWithTag: spellCheckerDocumentTag
            ) { @Sendable [weak self] _, results, orthography, wordCount in
                // They are only read from here on.
                nonisolated(unsafe) let results = results, orthography = orthography
                Task { @MainActor in self?.show(results, for: text, at: range, types: kinds, orthography, wordCount) }
            }
        }
    }

    /// Marks mistakes in a text, if it is still in the same place. Otherwise it stays marked for another check.
    private func show(
        _ results: [NSTextCheckingResult], for text: String, at range: NSRange, types: NSTextCheckingTypes,
        _ orthography: NSOrthography, _ wordCount: Int
    ) {
        let all = string as NSString
        guard !isComposing, NSMaxRange(range) <= all.length, all.substring(with: range) == text else { return checkMarkedParagraphsSoon() }
        layoutManager?.removeTemporaryAttribute(.needsSpellingCheck, forCharacterRange: range)
        // A corrected word can keep the mark on the letters that did not change.
        layoutManager?.removeTemporaryAttribute(.spellingState, forCharacterRange: range)
        let results = results.map { $0.adjustingRanges(offset: range.location) }
        super.handleTextCheckingResults(results, forRange: range, types: types, options: [:], orthography: orthography, wordCount: wordCount)
        // The system leaves out the word at the cursor, but here nobody is in the middle of typing it.
        for result in results where result.resultType == .spelling {
            setSpellingState(NSAttributedString.SpellingState.spelling.rawValue, range: result.range)
        }
    }

    /// The whole words that are wrong in a range. For a word alone, the system guesses the language, and in some of
    /// them even "teh" is right. So this looks at whole paragraphs.
    private func mistakes(in range: NSRange) -> Set<NSRange> {
        let text = string as NSString
        guard range.length > 0, NSMaxRange(range) <= text.length else { return [] }
        let paragraphs = text.paragraphRange(for: range)
        let results = NSSpellChecker.shared.check(
            text.substring(with: paragraphs), range: NSRange(location: range.location - paragraphs.location, length: range.length),
            types: NSTextCheckingResult.CheckingType.spelling.rawValue, options: nil, inSpellDocumentWithTag: spellCheckerDocumentTag,
            orthography: nil, wordCount: nil)
        return Set(results.map { NSRange(location: $0.range.location + paragraphs.location, length: $0.range.length) })
    }

    /// The system checks only the changed letters, so it may clear a part of a marked word. Then the
    /// rest of that mark has to stay.
    override func setSpellingState(_ value: Int, range charRange: NSRange) {
        var range = charRange
        let all = NSRange(location: 0, length: (string as NSString).length)
        if value == 0, range.length > 0, NSMaxRange(range) <= all.length {
            var mark = NSRange()
            let state = layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: range.location, longestEffectiveRange: &mark, in: all)
            if state as? Int ?? 0 != 0, mark.location < range.location {
                let end = NSMaxRange(range)
                range.location = min(NSMaxRange(mark), end)
                range.length = end - range.location
            }
            // The same for a mark that goes on after the end, if the whole word is still wrong.
            let end = NSMaxRange(range)
            if range.length > 0, end < all.length,
               layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: end, longestEffectiveRange: &mark, in: all) as? Int ?? 0 != 0,
               mark.location < end, mistakes(in: mark).contains(mark) {
                range.length = max(mark.location - range.location, 0)
            }
        }
        if range.length > 0 || charRange.length == 0 { super.setSpellingState(value, range: range) }
    }

    /// The system calls this while someone types, too, but then without options. With some, it is for a menu item
    /// such as Replace Quotes, or for the Substitutions panel.
    override func checkText(in range: NSRange, types: NSTextCheckingTypes, options: [NSSpellChecker.OptionKey: Any] = [:]) {
        if !options.isEmpty { finishInput(for: .command) }
        isSubstituting = !options.isEmpty
        defer { isSubstituting = false }
        super.checkText(in: range, types: types, options: options)
    }

    /// Makes the changes that someone asked for, as one step to undo.
    private func substitute(_ results: [NSTextCheckingResult]) {
        let kinds: NSTextCheckingResult.CheckingType = [.quote, .dash, .replacement], text = string as NSString
        session.performAsOneStep {
            // Links first, because they leave every place as it is.
            for result in results where result.resultType == .link && session.document.linkRange(at: result.range.location + 1) == nil {
                session.perform(.addLink(text.substring(with: result.range), to: Range(result.range)!))
            }
            let replacements = results.filter { kinds.contains($0.resultType) }.compactMap { result in
                result.replacementString.map { TextReplacement(Range(result.range)!, with: $0) }
            }
            if !replacements.isEmpty { session.perform(.replaceText(replacements)) }
        }
    }

    /// Option-Escape shows words to choose from, and each one appears in the text right away. Only the last one is
    /// a step to undo, or none if nobody chose any.
    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        if let shownCompletion, shownCompletion == session.moment { session.perform(.undo) }
        shownCompletion = nil
        guard let range = Range(charRange), (string as NSString).substring(with: charRange) != word else { return }
        session.perform(.replaceText([TextReplacement(range, with: word)]))
        if !flag { shownCompletion = session.moment }
    }

    /// The system marks mistakes. `TypingAssistant` makes the changes, as commands.
    override func handleTextCheckingResults(
        _ results: [NSTextCheckingResult], forRange range: NSRange, types: NSTextCheckingTypes,
        options: [NSSpellChecker.OptionKey: Any] = [:], orthography: NSOrthography, wordCount: Int
    ) {
        if isSubstituting { return substitute(results) }
        // The text can change before the results arrive.
        let words = results.filter { $0.resultType == .spelling }.map(\.range)
        let stillWrong = words.isEmpty ? [] : mistakes(in: words.dropFirst().reduce(words[0]) { $0.union($1) })
        guard composition?.isSpeech != true, stillWrong.isSuperset(of: words) else {
            let all = NSRange(location: 0, length: (string as NSString).length)
            return recheckSpelling(around: [NSIntersectionRange(range, all)])
        }
        let marks: NSTextCheckingResult.CheckingType = [.spelling, .grammar, .orthography]
        super.handleTextCheckingResults(
            results.filter { marks.contains($0.resultType) }, forRange: range, types: types,
            options: options, orthography: orthography, wordCount: wordCount
        )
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
            case .list(let range, let kind):
                guard session.firstParagraph.paragraph.format.list == nil else { continue }
                // Undoing this leaves the characters that were typed.
                session.performAsOneStep {
                    session.perform(.select(range.lowerBound + start..<range.upperBound + start))
                    session.perform(.delete(.backward, .character))
                    session.perform(.toggleList(kind))
                }
            }
        }
    }
}

private extension NSAttributedString.Key {
    static let needsSpellingCheck = NSAttributedString.Key("TbirdNeedsSpellingCheck")
}
