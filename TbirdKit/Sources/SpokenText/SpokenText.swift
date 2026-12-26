import Decisions
import Foundation

/// A phrase as words and marks: "hello comma Sam" is the words "hello", a comma, and the word "Sam".
/// It knows nothing about where it will be written, or about any app.
public struct SpokenText: Hashable, Sendable {
    public enum Part: Hashable, Sendable {
        case words(String)
        case mark(Mark)
    }

    public let parts: [Part]

    public init(_ parts: [Part]) { self.parts = parts }

    public var marks: [Mark] {
        parts.compactMap { if case .mark(let mark) = $0 { mark } else { nil } }
    }

    // MARK: Writing

    /// Text that is ready for one place in a document.
    public struct Written: Hashable, Sendable {
        /// Line breaks are "\n".
        public let text: String
        /// Whether it goes right beside the text before or after it, without a space.
        public let touchesBefore: Bool
        public let touchesAfter: Bool
        /// Whether a space that is already there has to go, as before a comma.
        public let removesSpaceBefore: Bool
    }

    /// `previous` is the character before the place, or `nil` at the start of a paragraph. If a
    /// sentence starts there, the first word gets a capital letter.
    public func written(after previous: Character?, startsSentence: Bool = false) -> Written {
        var text = "", touches = true, needsCapital = startsSentence, before = Mark.Before.space
        for part in parts {
            switch part {
            case .words(let words):
                if !touches, let first = words.first, !Self.automatic.contains(first) { text += " " }
                let isAfterComma = (text.last { $0 != " " } ?? previous).map { ",;".contains($0) } ?? false
                text += needsCapital ? Self.capitalized(words) : isAfterComma ? Self.continued(words) : words
                touches = false
                needsCapital = false
            case .mark(var mark):
                if let opening = mark.openingAndClosing.first, let closing = mark.openingAndClosing.last {
                    let hasOpenMark = text.last { [opening.text, closing.text].contains(String($0)) }.map { String($0) == opening.text } ?? false
                    let isOpening = text.isEmpty ? previous.map { $0.isWhitespace || "([{—".contains($0) } ?? true : !hasOpenMark
                    mark = isOpening ? opening : closing
                }
                if text.isEmpty { before = mark.before }
                if !touches, mark.before == .space { text += " " }
                text += mark.text
                touches = mark.touchesAfter
                if mark.endsSentence { needsCapital = true }
            }
        }
        return Written(text: text, touchesBefore: before != .space, touchesAfter: touches, removesSpaceBefore: before == .hugs)
    }

    private static func capitalized(_ words: String) -> String {
        // "iPhone" stays as it is.
        guard let first = words.first, words.prefix(while: { !$0.isWhitespace }).allSatisfy({ !$0.isUppercase }) else { return words }
        return first.uppercased() + words.dropFirst()
    }

    /// Recognizers write a capital after a pause, as if a new sentence started. After a comma that is
    /// wrong, but only a few words are certain not to be names.
    private static func continued(_ words: String) -> String {
        let first = words.prefix { $0.isLetter }
        return neverNames.contains(first.lowercased()) ? first.lowercased() + words.dropFirst(first.count) : words
    }

    private static let neverNames: Set = [
        "a", "an", "and", "as", "at", "because", "but", "for", "from", "he", "his", "how", "if", "in", "it", "my", "of", "on", "or", "our", "she", "so", "than",
        "that", "the", "their", "then", "there", "they", "this", "to", "we", "what", "when", "where", "which", "while", "who", "with", "you", "your",
    ]

    /// Punctuation that recognizers add by themselves.
    public static let automatic: Set<Character> = [".", ",", ";", ":", "!", "?", "…"]
}

extension MarkList {
    // MARK: Reading text

    /// Finds the marks in dictated text.
    ///
    /// A name after "a" or "the" is an ordinary word, and so is one before "of": "a long period of time".
    public func text(from phrase: String) -> SpokenText {
        let words = Words(phrase)
        if let mark = marks.first(where: { $0.wordingsAloneInText.contains { Words($0).texts == words.texts } }) { return SpokenText([.mark(mark)]) }
        if let marks = marks(in: words, from: 0, allowsOtherWords: false) { return SpokenText(marks.map { .mark($0) }) }

        var parts: [SpokenText.Part] = [], start = phrase.startIndex, last: Mark?
        func add(to end: String.Index, before next: Mark?) {
            var text = phrase[start..<end]
            let hasWords = text.contains { !$0.isWhitespace && !SpokenText.automatic.contains($0) }
            // Punctuation by itself belongs to the marks around it, except after the last closing quote.
            let isAfterSentence = parts.dropLast().last.map { if case .mark(let mark) = $0 { mark.endsSentence } else { false } } ?? false
            if !hasWords, last == nil || next != nil || last?.automaticAfter != .kept || isAfterSentence { return }
            if let last, last.automaticAfter == .replaced { text = text.trimmed(start: true) { SpokenText.automatic.contains($0) } }
            switch next?.automaticBefore {
            case .replaced: text = text.trimmed(start: false) { SpokenText.automatic.contains($0) }
            case .replacedIfComma: text = text.trimmed(start: false) { $0 == "," }
            case .kept, nil: text = text.trimmed(start: false) { _ in false }
            }
            text = text.trimmed(start: true) { _ in false }
            if !text.isEmpty { parts.append(.words(String(text))) }
        }
        for (range, mark) in (named(in: words) + written(in: phrase)).sorted(by: { $0.0.lowerBound < $1.0.lowerBound }) {
            add(to: range.lowerBound, before: mark)
            parts.append(.mark(mark))
            last = mark
            start = range.upperBound
        }
        add(to: phrase.endIndex, before: nil)
        return SpokenText(parts)
    }

    /// Marks that are said by name.
    private func named(in words: Words) -> [(Range<String.Index>, Mark)] {
        var found: [(Range<String.Index>, Mark)] = [], index = 0
        func range(_ index: Int, _ count: Int) -> Range<String.Index> { words.words[index].range.lowerBound..<words.words[index + count - 1].range.upperBound }
        while index < words.words.count {
            if let (opening, closing, next) = pair(at: index, in: words) {
                found.append((range(index, 1), opening))
                // What is between them can hold marks, too.
                let inner = Words(String(words.original[words.words[index].range.upperBound..<words.words[next].range.lowerBound]))
                let offset = index + 1
                for position in inner.words.indices {
                    if let (mark, count) = mark(at: position, in: inner.texts, isAlone: false), !isOrdinary(position..<position + count, in: inner) {
                        found.append((range(offset + position, count), mark))
                    }
                }
                found.append((range(next, 1), closing))
                index = next + 1
            } else if let (mark, count) = mark(at: index, in: words.texts, isAlone: false), !isOrdinary(index..<index + count, in: words) {
                found.append((range(index, count), mark))
                index += count
            } else {
                index += 1
            }
        }
        return found
    }

    /// Marks that the recognizer wrote itself, where they need care: line breaks, quotes, and dashes. It
    /// was told to, so punctuation beside them stays. Other characters are fine as they are.
    private func written(in phrase: String) -> [(Range<String.Index>, Mark)] {
        var found: [(Range<String.Index>, Mark)] = []
        func add(_ range: Range<String.Index>, _ mark: Mark?) {
            guard var mark else { return }
            mark.automaticBefore = .kept
            mark.automaticAfter = .kept
            found.append((range, mark))
        }
        // Punctuation at the start belongs to the phrase before this one.
        if let first = phrase.first(where: { !$0.isWhitespace }), let index = phrase.firstIndex(of: first), SpokenText.automatic.contains(first) {
            add(index..<phrase.index(after: index), mark(for: String(first)))
        }
        for match in phrase.matches(of: /\n[ \n]*\n|\n/) { add(match.range, mark(for: match.output.count > 1 ? "\n\n" : "\n")) }
        for match in phrase.matches(of: #/ +[–—] +/#) { add(match.range, mark(for: "–")) }
        for match in phrase.matches(of: /"/) {
            let quote = mark(for: "\"")
            let hasSpaceBefore = phrase[..<match.range.lowerBound].last.map { $0.isWhitespace || "([".contains($0) } ?? true
            let hasSpaceAfter = phrase[match.range.upperBound...].first?.isWhitespace ?? true
            // The spaces show which one it is, unless it stands alone.
            add(match.range, hasSpaceBefore == hasSpaceAfter ? quote : hasSpaceBefore ? quote?.openingAndClosing.first : quote?.openingAndClosing.last)
        }
        return found
    }

    /// Reads a phrase that only asks for marks, such as "comma", "add a new line", or just ",".
    /// Returns `nil` if it says anything else.
    public func request(in phrase: String) -> SpokenText? {
        let words = Words(phrase)
        var start = words.texts.first.map(Self.verbs.contains) == true ? 1 : 0
        if start == 1, words.texts.dropFirst().first == "in" { start = 2 }
        return marks(in: words, from: start, allowsOtherWords: true).map { SpokenText($0.map { .mark($0) }) }
    }

    private static let otherWords: Set = ["a", "an", "the", "another", "1", "and", "then"]
    private static let verbs: Set = ["add", "insert", "type", "put", "enter", "write"]
    /// Words after which the name of a mark is an ordinary word. Only those that cannot end a sentence.
    /// Right after these, the name of a mark is an ordinary word.
    public static let articles: Set = ["a", "an", "the", "my", "your", "our", "their", "every"]

    private func isOrdinary(_ range: Range<Int>, in words: Words) -> Bool {
        func areTogether(_ first: Int, _ second: Int) -> Bool {
            words.original[words.words[first].range.upperBound..<words.words[second].range.lowerBound].allSatisfy(\.isWhitespace)
        }
        let isAfterArticle = range.lowerBound > 0 && Self.articles.contains(words.texts[range.lowerBound - 1]) && areTogether(range.lowerBound - 1, range.lowerBound)
        let isBeforeOf = range.upperBound < words.texts.count && words.texts[range.upperBound] == "of" && areTogether(range.upperBound - 1, range.upperBound)
        let isWithoutOpening = words.texts[range].elementsEqual(["unquote"]) && range.lowerBound > 0 && words.texts[range.lowerBound - 1] == "quote"
        return isAfterArticle || isBeforeOf || isWithoutOpening
    }

    /// "Quote" and the "unquote" after it. With nothing between them, as in "a quote unquote expert", they are words.
    private func pair(at index: Int, in words: Words) -> (Mark, Mark, closing: Int)? {
        guard let opening = marks.first(where: { $0.wordingsWhenClosed.contains(words.texts[index]) }),
              let quote = marks.first(where: { $0.openingAndClosing.first?.id == opening.id }), let closing = quote.openingAndClosing.last,
              let next = words.texts[(index + 1)...].firstIndex(where: { closing.wordings.contains($0) }), next > index + 1
        else { return nil }
        return (opening, closing, next)
    }

    /// The mark with the longest name at a word.
    private func mark(at index: Int, in words: [String], isAlone: Bool) -> (Mark, count: Int)? {
        var best: (Mark, count: Int)?
        for mark in marks {
            for wording in mark.wordings + (isAlone ? mark.wordingsAlone : []) {
                let pattern = WordPattern.prepared(wording)
                if pattern.count > best?.count ?? 0, words[index...].starts(with: pattern.words) { best = (mark, pattern.count) }
            }
        }
        return best
    }

    /// All marks from a word on, or `nil` if there is anything else. Other words are those of "a comma and a new line".
    private func marks(in words: Words, from start: Int, allowsOtherWords: Bool) -> [Mark]? {
        var found: [Mark] = [], index = start, endsWithMark = true
        var end = start == 0 ? words.original.startIndex : words.words[start - 1].range.upperBound
        while true {
            let next = index < words.words.count ? words.words[index].range.lowerBound : words.original.endIndex
            guard let symbols = symbols(in: words.original[end..<next], followsWord: index > 0) else { return nil }
            found += symbols
            if !symbols.isEmpty { endsWithMark = true }
            guard index < words.words.count else { break }
            if let (mark, count) = mark(at: index, in: words.texts, isAlone: true) {
                found.append(mark)
                index += count
                endsWithMark = true
            } else if allowsOtherWords, Self.otherWords.contains(words.texts[index]) {
                index += 1
                endsWithMark = false
            } else {
                return nil
            }
            end = words.words[index - 1].range.upperBound
        }
        return found.isEmpty || !endsWithMark ? nil : found
    }

    /// Marks that a recognizer has written as symbols already.
    private func symbols(in text: Substring, followsWord: Bool) -> [Mark]? {
        var rest = text, found: [Mark] = []
        // The period in "Comma." is not a second mark.
        if followsWord { rest = rest.drop { SpokenText.automatic.contains($0) && $0 != "…" } }
        while let first = rest.first {
            let matches = marks.flatMap { mark in mark.symbols.map { (mark, $0) } }.filter { rest.hasPrefix($0.1) }
            if let (mark, symbol) = matches.max(by: { $0.1.count < $1.1.count }) {
                found.append(mark)
                rest = rest.dropFirst(symbol.count)
            } else if first == " " {
                rest = rest.dropFirst()
            } else {
                return nil
            }
        }
        return found
    }
}

extension Substring {
    /// Removes spaces, and other characters, from one end.
    fileprivate func trimmed(start: Bool, _ isExtra: (Character) -> Bool) -> Substring {
        var text = self
        if start {
            while let first = text.first, first.isWhitespace || isExtra(first) { text = text.dropFirst() }
        } else {
            while let last = text.last, last.isWhitespace || isExtra(last) { text = text.dropLast() }
        }
        return text
    }
}
