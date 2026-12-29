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
        let all = original.matches(of: /[0-9]+(?:st|nd|rd|th)\b|[0-9]+(?:\.[0-9]+)?|[\p{L}\p{N}]+(?:['’][\p{L}\p{N}]+)*/.ignoresCase()).map {
            Word(text: original[$0.range].lowercased().replacing(/['’]/, with: ""), range: $0.range)
        }
        var found: [Word] = [], position = 0
        while position < all.count {
            // "Twenty one" is one number.
            let number = Self.spelledNumber(all[position...]), end = position + (number?.count ?? 1)
            found.append(Word(text: number?.text ?? all[position].text, range: all[position].range.lowerBound..<all[end - 1].range.upperBound))
            position = end
        }
        words = found
    }

    /// The number that some words start with, such as "two hundred and five", "twenty first", or "one point five", and how
    /// many words that is.
    private static func spelledNumber(_ words: ArraySlice<Word>) -> (text: String, count: Int)? {
        let whole = wholeNumber(words), isWhole = whole.map { Int($0.text) != nil } ?? words.first.map { Int($0.text) != nil } ?? false
        guard isWhole, let first = words.first else { return whole }
        let (text, count) = whole ?? (first.text, 1), rest = words.dropFirst(count).map(\.text)
        if rest.starts(with: ["and", "a", "half"]) { return (text + ".5", count + 3) }
        let decimals = rest.first == "point" ? rest.dropFirst().map { ones[$0] ?? Int($0) }.prefix { $0.map { 0...9 ~= $0 } == true }.compactMap(\.self) : []
        return decimals.isEmpty ? whole : (text + "." + decimals.map(String.init).joined(), count + 1 + decimals.count)
    }

    private static func wholeNumber(_ words: ArraySlice<Word>) -> (text: String, count: Int)? {
        // `room` is how much can still be added: less than 10 after "twenty".
        var thousands = 0, rest = 0, room = 0, count = 0
        for (index, word) in words.enumerated() {
            let text = word.text
            if text == "and", index == count, room >= 100 { continue }
            if let number = ones[text] ?? tens[text], count == 0 || 1..<max(room, 1) ~= number {
                rest += number
                room = tens[text] == nil ? 0 : 10
            } else if let place = ordinals[text], 1..<max(room, 1) ~= place {
                return (ordinal(thousands + rest + place), index + 1)
            } else if let times = multiples[text], index == count, count == 0 || 1..<times ~= rest {
                rest = max(rest, 1) * times
                room = times == 12 ? 0 : times
                if times == 1000 { (thousands, rest) = (rest, 0) }
            } else if count == 0, let digits = Int(text), let next = words.dropFirst().first, multiples[next.text] != nil {
                rest = digits
            } else {
                break
            }
            count = index + 1
        }
        return count == 0 ? nil : (String(thousands + rest), count)
    }

    public var texts: [String] { words.map(\.text) }

    /// The number that a word stands for. Only digits count: "nan" and "infinity" are ordinary words.
    public static func number(_ text: String) -> Double? { text.utf8.allSatisfy { (48...57).contains($0) || $0 == 46 } ? Double(text) : nil }

    /// The place that a word stands for, such as 3 for "third" and "3rd".
    public static func ordinal(_ text: String) -> Int? {
        ordinals[text] ?? (text.wholeMatch(of: /([0-9]+)(?:st|nd|rd|th)/)?.1).flatMap { Int($0) }
    }

    /// "3rd"
    public static func ordinal(_ number: Int) -> String {
        let ending = 11...13 ~= number % 100 ? "th" : [1: "st", 2: "nd", 3: "rd"][number % 10] ?? "th"
        return "\(number)\(ending)"
    }

    /// The original text from one word to the end.
    public func text(from index: Int) -> String {
        words.indices.contains(index) ? String(original[words[index].range.lowerBound...]) : ""
    }

    private static let ones: [String: Int] = Dictionary(uniqueKeysWithValues: [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ].enumerated().map { ($1, $0) })
    private static let tens = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    private static let multiples = ["dozen": 12, "hundred": 100, "thousand": 1000]
    private static let ordinals: [String: Int] = Dictionary(uniqueKeysWithValues: [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth",
        "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth",
    ].enumerated().map { ($1, $0 + 1) })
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
