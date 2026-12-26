import Foundation
import Synchronization

/// A text split into words that are easy to compare: lowercase, without punctuation, and with
/// numbers as digits, so "Twenty-one Words!" becomes "21", "words".
public struct Words: Hashable, Sendable {
    public struct Word: Hashable, Sendable {
        public let text: String
        /// Where the word is in the original text.
        public let range: Range<String.Index>
    }

    public let original: String
    public let words: [Word]

    public init(_ original: String) {
        self.original = original
        var found: [Word] = []
        for match in original.matches(of: /[0-9]+(?:\.[0-9]+)?|[\p{L}\p{N}]+(?:['’][\p{L}\p{N}]+)*/) {
            let text = original[match.range].lowercased().replacing(/['’]/, with: "")
            if let ones = Self.ones[text], let last = found.last, Self.tens.values.contains(last.text),
               original[last.range].first?.isNumber == false, ones < 10, ones > 0 {
                // "Twenty one" is one number.
                found[found.count - 1] = Word(text: String((Int(last.text) ?? 0) + ones), range: last.range.lowerBound..<match.range.upperBound)
            } else {
                found.append(Word(text: Self.ones[text].map(String.init) ?? Self.tens[text] ?? text, range: match.range))
            }
        }
        words = found
    }

    public var texts: [String] { words.map(\.text) }

    /// The number that a word stands for. Only digits count: "nan" and "infinity" are ordinary words.
    public static func number(_ text: String) -> Double? { text.utf8.allSatisfy { (48...57).contains($0) || $0 == 46 } ? Double(text) : nil }

    /// The original text from one word to the end.
    public func text(from index: Int) -> String {
        words.indices.contains(index) ? String(original[words[index].range.lowerBound...]) : ""
    }

    private static let ones: [String: Int] = Dictionary(uniqueKeysWithValues: [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ].enumerated().map { ($1, $0) })
    private static let tens = [
        "twenty": "20", "thirty": "30", "forty": "40", "fifty": "50", "sixty": "60", "seventy": "70", "eighty": "80", "ninety": "90",
    ]
}

/// A wording to look for. An ellipsis stands for any words, or none: "take … out" matches "take it out".
public struct WordPattern: Hashable, Sendable {
    /// Words that belong together, in order, with gaps between the groups.
    private let groups: [[String]]
    /// How many words have to match. More words make a better match.
    public let count: Int

    public init(_ text: String) {
        groups = text.split(separator: "…").map { Words(String($0)).texts }.filter { !$0.isEmpty }
        count = groups.reduce(0) { $0 + $1.count }
    }

    /// Preparing a wording takes far longer than looking for it, and the same ones come up each
    /// time, so this remembers them. Use it for wordings from a fixed list.
    public static func prepared(_ text: String) -> WordPattern {
        known.withLock { known in
            if let pattern = known[text] { return pattern }
            let pattern = WordPattern(text)
            known[text] = pattern
            return pattern
        }
    }

    private static let known = Mutex<[String: WordPattern]>([:])

    public var words: [String] { groups.flatMap { $0 } }

    /// The first place where the pattern matches, from its first word to its last.
    public func firstMatch(in words: [String]) -> Range<Int>? {
        let matched = matchedIndices(in: words)
        return matched.first.map { $0..<matched.last! + 1 }
    }

    /// The same, but only the words of the pattern, without those in the gaps.
    public func matchedIndices(in words: [String]) -> [Int] {
        guard let first = groups.first else { return [] }
        for start in words.indices where words[start...].starts(with: first) {
            var end = start + first.count, isComplete = true
            var matched = Array(start..<end)
            for group in groups.dropFirst() {
                guard let next = (end..<max(end, words.count)).first(where: { words[$0...].starts(with: group) }) else {
                    isComplete = false
                    break
                }
                end = next + group.count
                matched += next..<end
            }
            if isComplete { return matched }
        }
        return []
    }
}
