import Foundation

/// Finds phrases that are complete once they are said.
struct QuickPhrases {
    enum Match { case complete, canGoOn }

    /// Silence that is long enough to set a quick phrase apart from the words beside it, in seconds.
    static let gap = 0.3

    private let phrases: Set<String>

    init(_ phrases: [String]) { self.phrases = Set(phrases.map(Self.plain)) }

    /// Whether the last words are a quick phrase. Some can go on: "undo" could become "undo that".
    func ending(of text: String) -> Match? {
        let text = " " + Self.plain(text)
        guard let phrase = phrases.filter({ text.hasSuffix(" " + $0) }).max(by: { $0.count < $1.count }) else { return nil }
        return phrases.contains { $0.hasPrefix(phrase + " ") } ? .canGoOn : .complete
    }

    /// Makes separate phrases of the quick ones that have silence around them. Other words are only
    /// cut at a silence of a given length, and then at line breaks too, so that undoing takes back no more
    /// than a paragraph.
    func split(_ heard: Recognizer.Heard, atSilenceOf length: Double? = nil) -> [String] {
        var parts: [(text: String, end: Double, silence: Double, isBreak: Bool)] = []
        for word in heard.words {
            // Punctuation that nobody said takes no time.
            let isPunctuation = word.end - word.start < 0.05 && !word.text.contains { $0.isLetter || $0.isNumber || $0.isNewline }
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
        guard result.count > 1 else { return [heard.text] }
        // The recognizer writes a comma for the pause before a quick phrase.
        return result.indices.map { index in
            let text = result[index].text.trimmingCharacters(in: .whitespaces)
            return index + 1 < result.count && result[index + 1].isQuick && text.hasSuffix(",") && text.count > 1 ? String(text.dropLast()) : text
        }
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ")
    }
}
