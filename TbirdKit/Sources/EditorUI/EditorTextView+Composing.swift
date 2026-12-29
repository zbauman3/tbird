import AppKit
import EditorCore

/// Unfinished text: accents, Japanese input, inline suggestions, and words that are being spoken.
extension EditorTextView {
    /// Marks the part of unfinished text that is only an inline suggestion from the system.
    static let completion = NSAttributedString.Key("NSTextCompletion")

    /// Unfinished text, and what it stands in for.
    ///
    /// An inline suggestion temporarily replaces the start of the word, which is already in the
    /// document, with the whole suggested word. So `range` can hold text, and `text` leaves out the
    /// suggested letters, because nobody typed those.
    struct Composition {
        /// In the document, which does not change until the text is finished.
        var range: Range<Int>
        var text = ""
        var isSuggestion = false
        /// The look of text typed at the cursor when this began.
        var look: [NSAttributedString.Key: Any]
        /// Speech that is not finished. Like a suggestion, it goes away as soon as anything else happens.
        var isSpeech = false
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard !isUnmarking else {
            return super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }
        // Someone starts an accent while words are being spoken. A place among those words means nothing without them.
        var replacementRange = replacementRange
        if composition?.isSpeech == true {
            showSpeech([])
            replacementRange.location = NSNotFound
        }
        let replacesText = replacementRange.location != NSNotFound
        let marked = string as? NSAttributedString ?? NSAttributedString(string: string as? String ?? "")
        // The system clears old suggestions as each letter is typed, even when there are none.
        if !isComposing, marked.length == 0, !replacesText || replacementRange.length == 0 { return }

        var current = composition ?? Composition(
            range: replacesText ? replacementRange.location..<NSMaxRange(replacementRange) : session.selection, look: typingAttributes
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
        mark(string, selectedRange, replacing: replacementRange)
        if hasMarkedText() {
            keepLook(current.look.filter { [.font, .baselineOffset].contains($0.key) })
        } else {
            isComposing = false
            composition = nil
            restoreText(current.range)
        }
    }

    /// Shows words at the cursor while they are being spoken. They are not part of the document, so
    /// they are not saved or undone. Without any, they go away. Each part has the look that it is going to have. `replaced` is how many characters before the
    /// cursor are hidden meanwhile, because the words are going to replace them.
    func showSpeech(_ parts: [(text: String, look: [NSAttributedString.Key: Any])], replacing replaced: Int = 0) {
        let text = parts.map(\.text).joined()
        guard !text.isEmpty else {
            if composition?.isSpeech == true { unmarkText() }
            return
        }
        // Someone may be typing an accent, or selecting text with the mouse.
        guard composition == nil || composition?.isSpeech == true, press == nil else { return }
        let selection = session.selection, range = max(selection.lowerBound - replaced, 0)..<selection.upperBound
        if composition?.range != range { showSpeech([]) }
        let isFirst = composition == nil
        if isFirst {
            // What the words stand in for stays in the document.
            let hidden = range == selection ? "" : (string as NSString).substring(with: NSRange(range))
            composition = Composition(range: range, text: hidden, isSuggestion: true, look: typingAttributes, isSpeech: true)
        }
        guard let look = composition?.look else { return }
        // The system adds a yellow background while the window is not in front. Speech goes on there too.
        if usualMarkedTextAttributes == nil { usualMarkedTextAttributes = .some(markedTextAttributes) }
        markedTextAttributes = [.foregroundColor: NSColor.secondaryLabelColor]
        mark(
            text, NSRange(location: (text as NSString).length, length: 0),
            replacing: isFirst && range != selection ? NSRange(range) : NSRange(location: NSNotFound, length: 0))
        // The system uses the color and the underline of normal composing, whatever the text has.
        var place = markedRange().location
        for part in parts {
            var attributes = part.look.merging([.foregroundColor: NSColor.secondaryLabelColor, .underlineStyle: 0]) { $1 }
            // These belong to the paragraph.
            for key in [NSAttributedString.Key.paragraphStyle, .listMarker] { attributes[key] = look[key] }
            let length = (part.text as NSString).length
            textStorage?.setAttributes(attributes, range: NSRange(location: place, length: length))
            place += length
        }
        keepLook([:])
        scrollRangeToVisible(selectedRange())
    }

    private func mark(_ text: Any, _ selected: NSRange, replacing range: NSRange) {
        isComposing = true
        isMarking = true
        defer { isMarking = false }
        super.setMarkedText(text, selectedRange: selected, replacementRange: range)
    }

    /// The system can give unfinished text the look of the previous unfinished text, from anywhere in the
    /// document. The paragraph would then leave its table cell or lose its list marker.
    private func keepLook(_ textLook: [NSAttributedString.Key: Any]) {
        guard let storage = textStorage, let look = composition?.look else { return }
        let marked = markedRange(), text = storage.mutableString
        storage.beginEditing()
        storage.addAttributes(textLook, range: marked)
        if let style = look[.paragraphStyle] { storage.addAttribute(.paragraphStyle, value: style, range: text.paragraphRange(for: marked)) }
        // Later lines get a marker of their own once they are finished.
        storage.removeAttribute(.listMarker, range: marked)
        if let marker = look[.listMarker] {
            storage.addAttribute(.listMarker, value: marker, range: text.paragraphRange(for: NSRange(location: marked.location, length: 0)))
        }
        storage.endEditing()
    }

    /// Keys such as the arrows act on the document. So letters that were typed go into it first, and words
    /// that nobody typed go away.
    override func doCommand(by selector: Selector) {
        finishInput(for: .command)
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

    /// Where some changes to the text on screen belong once the unfinished text is finished or gone. What only
    /// changes words that go away is left out.
    func withoutUnfinishedText(_ replacements: [TextReplacement]) -> [TextReplacement] {
        guard let composition, composition.isSuggestion else { return replacements }
        let shown = markedRange()
        let left = composition.isSpeech ? composition.range.count : (composition.text as NSString).length
        func position(_ onScreen: Int) -> Int {
            if onScreen <= shown.location { return onScreen }
            return onScreen >= NSMaxRange(shown) ? onScreen - shown.length + left : shown.location + left
        }
        return replacements.compactMap {
            let range = position($0.range.lowerBound)..<position($0.range.upperBound)
            return range.isEmpty && !$0.range.isEmpty ? nil : TextReplacement(range, with: $0.text)
        }
    }

    func finishComposing(with text: String) {
        let range = composition?.range ?? session.selection
        // The system inserts the unfinished text from inside this call. Let it, so that it stops
        // treating the text as unfinished, and then put the document's own text back.
        isUnmarking = true
        super.unmarkText()
        isUnmarking = false
        isComposing = false
        composition = nil
        if let usual = usualMarkedTextAttributes {
            markedTextAttributes = usual
            usualMarkedTextAttributes = nil
        }
        restoreText(range)

        let old = (string as NSString).substring(with: NSRange(range))
        guard text != old else { return }
        if range == session.selection {
            if !text.isEmpty { session.perform(.insertText(text)) }
        } else if text.hasPrefix(old), session.selection == range.upperBound..<range.upperBound {
            // Only the new letters are typing, so they join the same undo step.
            session.perform(.insertText(String(text.dropFirst(old.count))))
        } else {
            session.perform(.replaceText([TextReplacement(range, with: text)]))
        }
    }
}
