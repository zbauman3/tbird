import EditorCore
import SpokenText

/// Writes spoken text into a document, so that it fits the text around the cursor: spaces and capital
/// letters. All punctuation in it was said, so it stays.
@MainActor
final class DictationWriter {
    private let editor: EditorSession

    init(editor: EditorSession) { self.editor = editor }

    /// The document as it would be with the text in it. Changes nothing.
    func document(with text: SpokenText) -> RichDocument {
        let copy = EditorSession(document: editor.document)
        copy.perform(.select(editor.selection))
        DictationWriter(editor: copy).write(text)
        return copy.document
    }

    /// How the text would look at the cursor, and how many characters before the cursor it would replace.
    /// Changes nothing.
    func preview(_ text: SpokenText) -> (text: String, replaced: Int) {
        let cursor = editor.selection, document = editor.document
        var start = cursor.lowerBound
        func written() -> SpokenText.Written { text.written(after: document.character(before: start), startsSentence: document.startsSentence(at: start)) }
        var result = written()
        if result.removesSpaceBefore, cursor.isEmpty, document.character(before: start) == " " {
            start -= 1
            result = written()
        }
        let spaces = document.spaces(for: result.text, replacing: start..<cursor.upperBound)
        return (
            (result.touchesBefore ? "" : spaces.before) + result.text + (result.touchesAfter ? "" : spaces.after),
            cursor.lowerBound - start
        )
    }

    /// Writes at the cursor. Each phrase is its own step when undoing.
    func write(_ text: SpokenText) {
        let (string, replaced) = preview(text)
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
    }
}
