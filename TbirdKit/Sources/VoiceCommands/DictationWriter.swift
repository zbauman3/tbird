import EditorCore
import SpokenText

/// Spoken text, and how it looks.
struct Dictation {
    /// The look of everything from a place in one of the parts on.
    struct Look {
        let part: Int
        /// In characters of the part.
        let offset: Int
        let format: TextFormat
    }

    let text: SpokenText
    /// In order. Empty if all of it looks like text typed at the cursor. Otherwise the first one counts from the start.
    var looks: [Look] = []

    init(_ text: SpokenText) { self.text = text }

    /// Finds the marks in a phrase. `looks` tells from which character of it on text looks different.
    init(_ phrase: String, marks: MarkList, looks: [(position: Int, look: TextFormat)] = []) {
        let (text, starts) = marks.read(phrase)
        self.text = text
        self.looks = looks.map { position, format in
            let place = phrase.index(phrase.startIndex, offsetBy: position, limitedBy: phrase.endIndex) ?? phrase.endIndex
            guard let part = starts.lastIndex(where: { $0 <= place }) else { return Look(part: 0, offset: 0, format: format) }
            // A mark looks as it did when someone began to say its name.
            if case .mark = text.parts[part] { return Look(part: starts[part] < place ? part + 1 : part, offset: 0, format: format) }
            return Look(part: part, offset: phrase.distance(from: starts[part], to: place), format: format)
        }
    }
}

extension TextFormat {
    fileprivate var showsOnSpaces: Bool { underline == true || strikethrough == true || highlight != nil }
}

/// Writes spoken text into a document, so that it fits the text around the cursor: spaces and capital
/// letters. All punctuation in it was said, so it stays.
@MainActor
final class DictationWriter {
    private let editor: EditorSession

    init(editor: EditorSession) { self.editor = editor }

    /// The document as it would be with the text in it. Changes nothing.
    func document(with dictation: Dictation) -> RichDocument {
        let copy = EditorSession(document: editor.document)
        copy.perform(.select(editor.selection))
        // Only there if nothing is selected.
        copy.perform(.formatTyping(editor.directFormat))
        DictationWriter(editor: copy).write(dictation)
        return copy.document
    }

    /// How the text would look at the cursor, and how many characters before the cursor it would replace.
    /// Changes nothing.
    func preview(_ dictation: Dictation) -> (runs: [Run], replaced: Int) {
        let cursor = editor.selection, document = editor.document, text = dictation.text
        var start = cursor.lowerBound
        func written() -> SpokenText.Written { text.written(after: document.character(before: start), startsSentence: document.startsSentence(at: start)) }
        var result = written()
        if result.removesSpaceBefore, cursor.isEmpty, document.character(before: start) == " " {
            start -= 1
            result = written()
        }
        let spaces = document.spaces(for: result.text, replacing: start..<cursor.upperBound)
        let before = result.touchesBefore ? "" : spaces.before
        let string = before + result.text + (result.touchesAfter ? "" : spaces.after)
        return (runs(of: string, dictation.looks, starts: result.starts.map { $0 + before.count }), cursor.lowerBound - start)
    }

    private func runs(of string: String, _ looks: [Dictation.Look], starts: [Int]) -> [Run] {
        guard !string.isEmpty else { return [] }
        guard let first = looks.first else { return [Run(string, editor.directFormat)] }
        var runs: [Run] = [], rest = Substring(string), position = 0, format = first.format
        for look in looks.dropFirst() {
            let place = starts.indices.contains(look.part) ? starts[look.part] + look.offset : string.count
            var part = rest.prefix(max(place - position, 0))
            // The space between belongs to the words before it, but a line under it would stick out.
            if format.showsOnSpaces, part.last == " " { part.removeLast() }
            if !part.isEmpty { runs.append(Run(String(part), format)) }
            rest = rest.dropFirst(part.count)
            position += part.count
            format = look.format
        }
        if !rest.isEmpty { runs.append(Run(String(rest), format)) }
        return runs
    }

    /// Writes at the cursor. Each phrase is its own step when undoing. Text typed after it looks as it would have before.
    func write(_ dictation: Dictation) {
        let (runs, replaced) = preview(dictation), look = editor.directFormat
        editor.endTyping()
        guard !runs.isEmpty else { return }
        editor.performAsOneStep(named: "Dictation") {
            for _ in 0..<replaced { editor.perform(.delete(.backward, .character)) }
            for run in runs {
                if !dictation.looks.isEmpty { editor.perform(.formatTyping(run.format)) }
                for (index, line) in run.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    // The same as the Return key, so a list goes on.
                    if index > 0 { editor.perform(.insertParagraph) }
                    if !line.isEmpty { editor.perform(.insertText(String(line))) }
                }
            }
            if !dictation.looks.isEmpty, runs.last?.format != look { editor.perform(.formatTyping(look)) }
        }
        editor.endTyping()
    }
}
