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
    ///
    /// `isFollowed` tells whether a quick phrase comes right after these words.
    func split(_ heard: Recognizer.Heard, atSilenceOf length: Double? = nil, isFollowed: Bool = false) -> [String] {
        var parts: [(text: String, end: Double, silence: Double, isBreak: Bool)] = []
        for word in heard.words {
            let isPunctuation = word.isAddedPunctuation
            let isBreak = length != nil && word.text.allSatisfy(\.isWhitespace)
            if let last = parts.last, isPunctuation || !isBreak && !last.isBreak && word.start - last.end < Self.gap {
                parts[parts.count - 1] = (last.text + word.text, isPunctuation ? last.end : word.end, last.silence, last.isBreak)
            } else {
                parts.append((word.text, word.end, parts.last.map { word.start - $0.end } ?? 0, isBreak))
            }
        }
        var result: [(text: String, isQuick: Bool, isBreak: Bool)] = []
        for part in parts {
            let isQuick = phrases.contains(Self.plain(part.text))
            if let last = result.last, !isQuick, !last.isQuick, !part.isBreak, !last.isBreak, part.silence < length ?? .infinity {
                result[result.count - 1].text += part.text
            } else {
                result.append((part.text, isQuick, part.isBreak))
            }
        }
        guard result.count > 1 || isFollowed else { return [heard.text] }
        // The recognizer writes a comma for the pause before a quick phrase.
        return result.indices.map { index in
            let text = result[index].text.trimmingCharacters(in: .whitespaces)
            let isBeforeQuick = index + 1 < result.count ? result[index + 1].isQuick : isFollowed
            return isBeforeQuick && text.hasSuffix(",") && text.count > 1 ? String(text.dropLast()) : text
        }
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
        for last in words.indices where !words[last].isAddedPunctuation {
            // One run can hold several words, so the phrase can start inside one.
            var text = "", found: Int?
            for first in words[...last].indices.reversed() {
                text = words[first].text + text
                if words[first].isAddedPunctuation { continue }
                let said = Self.plain(text)
                if phrases.contains(said) || found == nil && phrases.contains(where: { said.hasSuffix(" " + $0) }) { found = first }
                if said.count > longest { break }
            }
            guard let first = found, !isName(after: heard.part(..<first).text) else { continue }
            // The recognizer often stretches a word over a short silence, but then it writes a mark.
            let before = words[..<first].last
            let isApart = before.map { $0.isAddedPunctuation || $0.text.contains(where: \.isNewline) || words[first].start - $0.end > Self.shortGap } ?? true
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
