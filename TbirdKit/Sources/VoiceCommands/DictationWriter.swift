import EditorCore
import SpokenText

/// Writes spoken text into a document, so that it fits the text around the cursor: spaces, capital
/// letters, and punctuation that belongs to the phrase before it.
@MainActor
final class DictationWriter {
    private let editor: EditorSession
    private var lastWritten: LastWritten?

    init(editor: EditorSession) { self.editor = editor }

    /// How the text would look at the cursor, and how many characters before the cursor it would replace. Changes nothing.
    func preview(_ text: SpokenText) -> (text: String, replaced: Int) { place(text, in: context) }

    /// The document as it would be with the text in it. Changes nothing.
    func document(with text: SpokenText) -> RichDocument {
        let copy = EditorSession(document: editor.document)
        copy.perform(.select(editor.selection))
        DictationWriter(editor: copy).write(text, in: context)
        return copy.document
    }

    /// The next phrase has nothing to do with the last one.
    func startOver() { lastWritten = nil }

    /// What was written last. The next phrase can depend on it, because recognizers see speech as one
    /// text: punctuation for this phrase can come at the start of the next one, or by itself.
    private struct LastWritten {
        let text: SpokenText
        /// While this stays the same, undoing takes back exactly this text. The same document is not
        /// enough, because someone may have typed something and deleted it again.
        let moment: EditorSession.Moment
        /// How the text before it ended.
        let context: Context
    }

    private enum Context {
        /// Something else happened, so the start of the phrase does not belong to the text before it.
        case separate
        /// The phrase goes on from the one before it.
        case continued(endsAutomatically: Bool)
    }

    private var context: Context {
        guard let lastWritten, lastWritten.moment == editor.moment else { return .separate }
        // Punctuation at the end of words may come from the recognizer, but a mark by itself was said.
        guard case .words(let words) = lastWritten.text.parts.last else { return .continued(endsAutomatically: false) }
        return .continued(endsAutomatically: words.last.map(SpokenText.automatic.contains) ?? false)
    }

    /// The text as it fits at the cursor, and how many characters before the cursor it replaces.
    private func place(_ text: SpokenText, in context: Context) -> (text: String, replaced: Int) {
        let cursor = editor.selection, document = editor.document
        var parts = text.parts, start = cursor.lowerBound
        if case .mark(let mark) = parts.first, let symbol = mark.text.first, SpokenText.automatic.contains(symbol) || mark.automaticBefore == .replaced, cursor.isEmpty {
            let previous = document.character(before: start), isLeading = parts.count > 1 && SpokenText.automatic.contains(symbol)
            switch context {
            case .separate:
                if isLeading { parts.removeFirst() }
            case .continued(let endsAutomatically):
                guard let previous, SpokenText.automatic.contains(previous) else { break }
                // One of the two has to go. What was said, or came later, is the better one.
                if endsAutomatically { start -= 1 } else if isLeading { parts.removeFirst() }
            }
        }
        var written = SpokenText(parts).written(after: document.character(before: start), startsSentence: document.startsSentence(at: start))
        if written.removesSpaceBefore, cursor.isEmpty, document.character(before: start) == " " {
            start -= 1
            written = SpokenText(parts).written(after: document.character(before: start), startsSentence: document.startsSentence(at: start))
        }
        let spaces = document.spaces(for: written.text, replacing: start..<cursor.upperBound)
        return (
            (written.touchesBefore ? "" : spaces.before) + written.text + (written.touchesAfter ? "" : spaces.after),
            cursor.lowerBound - start
        )
    }

    /// Writes at the cursor. Each phrase is its own step when undoing.
    func write(_ text: SpokenText) { write(text, in: context) }

    private func write(_ text: SpokenText, in context: Context) {
        let (string, replaced) = place(text, in: context)
        editor.endTyping()
        guard !string.isEmpty else { return }
        editor.performAsOneStep(named: "Dictation") {
            for _ in 0..<replaced { editor.perform(.delete(.backward, .character)) }
            for (index, line) in string.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                // The same as the Return key, so a list goes on.
                if index > 0 { editor.perform(.insertParagraph) }
                if !line.isEmpty { editor.perform(.insertText(String(line))) }
            }
        }
        editor.endTyping()
        lastWritten = LastWritten(text: text, moment: editor.moment, context: context)
    }

    /// Adds punctuation to the end of the last phrase, as if it had been there from the start.
    func add(ending punctuation: String) {
        guard let last = lastWritten, case .continued(false) = context, case .words(let words) = last.text.parts.last else { return }
        // Undoing has to take back both at once.
        editor.perform(.undo)
        write(SpokenText(last.text.parts.dropLast() + [.words(words + punctuation.trimmingCharacters(in: .whitespacesAndNewlines))]), in: last.context)
    }
}
