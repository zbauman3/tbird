import Foundation

/// Finds phrases that are complete once they are said.
struct QuickPhrases {
    enum Match { case complete, canGoOn }

    /// Silence that is long enough to set a quick phrase apart from the words beside it, in seconds.
    static let gap = 0.3

    /// Without any silence, one word starts when the last one ends.
    static let shortGap = 0.05

    private let phrases: Set<String>
    private let longest: Int

    private let wordsBeforeNames: Set<String>

    /// Right after some words, such as "the", `isIn` and `first(in:)` do not count a phrase.
    init(_ phrases: [String], notAfter wordsBeforeNames: [String] = []) {
        self.wordsBeforeNames = Set(wordsBeforeNames)
        self.phrases = Set(phrases.map(Self.plain))
        longest = self.phrases.map(\.count).max() ?? 0
    }

    /// Whether the last words are a quick phrase. Some can go on: "undo" could become "undo that".
    func ending(of text: String) -> Match? {
        let text = " " + Self.plain(text)
        guard let phrase = phrases.filter({ text.hasSuffix(" " + $0) }).max(by: { $0.count < $1.count }) else { return nil }
        return phrases.contains { $0.hasPrefix(phrase + " ") } ? .canGoOn : .complete
    }

    /// Makes separate phrases of the quick ones that have silence around them. Other words are only
    /// cut at a silence of a given length, and then at line breaks too, so that undoing takes back no more
    /// than a paragraph.
    func split(_ heard: Recognizer.Heard, atSilenceOf length: Double? = nil) -> [Recognizer.Heard] {
        func isBreak(_ range: Range<Int>) -> Bool { length != nil && heard.words[range].allSatisfy { $0.text.allSatisfy(\.isWhitespace) } }
        func isQuick(_ range: Range<Int>) -> Bool { phrases.contains(Self.plain(heard.part(range).text)) }
        func silence(before index: Int) -> Double { heard.words[index].start - heard.words[index - 1].end }
        var parts: [Range<Int>] = []
        for index in heard.words.indices {
            if let last = parts.last, !isBreak(index..<index + 1), !isBreak(last), silence(before: index) < Self.gap {
                parts[parts.count - 1] = last.lowerBound..<index + 1
            } else {
                parts.append(index..<index + 1)
            }
        }
        var result: [Range<Int>] = []
        for part in parts {
            if let last = result.last, !isQuick(part), !isQuick(last), !isBreak(part), !isBreak(last), silence(before: part.lowerBound) < length ?? .infinity {
                result[result.count - 1] = last.lowerBound..<part.upperBound
            } else {
                result.append(part)
            }
        }
        return result.map(heard.part)
    }

    /// Whether the text has one of the phrases in it, with anything around it.
    func isIn(_ text: String) -> Bool {
        let text = " " + Self.plain(text) + " "
        return phrases.contains { phrase in
            text.ranges(of: " " + phrase + " ").contains { !isName(after: String(text[..<$0.lowerBound])) }
        }
    }

    /// The words of the first of these phrases, or `nil`. The longest wins: "switch to command mode", not just
    /// "command mode". `isApart` tells whether there is a short silence before it.
    func first(in heard: Recognizer.Heard) -> (words: Range<Int>, isApart: Bool)? {
        let words = heard.words
        for last in words.indices {
            // One run can hold several words, so the phrase can start inside one.
            var text = "", found: Int?
            for first in words[...last].indices.reversed() {
                text = words[first].text + text
                // A mark or a line break before the phrase belongs to the words before it.
                guard words[first].text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
                let said = Self.plain(text)
                if phrases.contains(said) || found == nil && phrases.contains(where: { said.hasSuffix(" " + $0) }) { found = first }
                if said.count > longest { break }
            }
            guard let first = found, !isName(after: heard.part(..<first).text) else { continue }
            // The recognizer often stretches a word over a short silence, so only a yes is certain.
            let before = words[..<first].last
            let isApart = before.map { $0.text.contains(where: \.isNewline) || words[first].start - $0.end > Self.shortGap } ?? true
            return (first..<last + 1, isApart && phrases.contains(Self.plain(heard.part(first..<last + 1).text)))
        }
        return nil
    }

    /// The last word of a phrase that was in the unfinished words, if only that word got lost since.
    func missing(from heard: Recognizer.Heard, heardIn unfinished: Recognizer.Heard) -> String? {
        guard isIn(unfinished.text), !isIn(heard.text) else { return nil }
        let text = " " + Self.plain(heard.text), before = " " + Self.plain(unfinished.text) + " "
        for phrase in phrases where before.contains(" " + phrase + " ") {
            let words = phrase.split(separator: " ")
            if words.count > 1, text.hasSuffix(" " + words.dropLast().joined(separator: " ")) { return String(words[words.count - 1]) }
        }
        return nil
    }

    private func isName(after text: String) -> Bool {
        Self.plain(text).split(separator: " ").last.map { wordsBeforeNames.contains(String($0)) } ?? false
    }

    static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ")
    }
}
