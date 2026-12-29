import Decisions
import EditorCore

/// Finds the numbers in a phrase, and what they count: "the last 3 words", "the third word", "size 18".
///
/// Plain code does this for every model. Each number counts one thing, so what is left over at the end was not understood.
struct PhraseNumbers {
    private let texts: [String]
    private let tuning: VoiceTuning
    private var used: Set<Int> = []

    init(_ words: Words, _ tuning: VoiceTuning) {
        texts = words.texts
        self.tuning = tuning
    }

    /// Whether a word can be a number, wherever it is.
    static func canCount(_ text: String, _ tuning: VoiceTuning) -> Bool {
        Words.number(text) != nil || Words.ordinal(text) != nil || tuning.amounts[text] != nil
    }

    private func index(of unit: String, from start: Int = 0) -> Int? {
        texts[min(start, texts.count)...].firstIndex { $0.hasPrefix(unit) || unit == "character" && $0.hasPrefix("letter") }
    }

    private func amount(at index: Int) -> Double? {
        // The "one" of "make this one bold" is not a number.
        if index > 0, texts[index] == "1", tuning.wordsBeforePronounOne.contains(texts[index - 1]) { return nil }
        return used.contains(index) ? nil : Words.number(texts[index]) ?? tuning.amounts[texts[index]].map(Double.init)
    }

    /// "The third word", "the second to last word", "the word before last", or "word 3". "The first word" is up to the model, like "the last word".
    mutating func place(of unit: TextUnit) -> Target.Place? {
        index(of: unit.rawValue).flatMap { place(ofUnitAt: $0) }
    }

    /// The same for what the unit is in: "the last word of the third paragraph", or "of the next paragraph". `nil` is
    /// the one with the cursor.
    mutating func place(of container: TextUnit, around unit: TextUnit) -> Target.Place? {
        guard container != .document, let unitIndex = index(of: unit.rawValue), let index = index(of: container.rawValue, from: unitIndex + 1) else { return nil }
        if let place = place(ofUnitAt: index) { return place }
        let before = texts[index - 1], position = TargetQuestions.position.choices.first { $0.phrases.contains(before) }.flatMap { Target.Position(rawValue: $0.id) }
        return position.flatMap { $0 == .current ? nil : Target.Place(position: $0) }
    }

    private mutating func place(ofUnitAt unitIndex: Int) -> Target.Place? {
        guard texts[unitIndex] != "document" else { return nil }
        let isFromEnd = unitIndex > 0 && texts[unitIndex - 1] == "last"
        let skipped = isFromEnd ? ["last", "to", "from", "the"] : ["whole", "entire", "full"]
        if let index = texts[..<unitIndex].lastIndex(where: { !skipped.contains($0) }) {
            if let number = Words.ordinal(texts[index]), number > 1 {
                used.insert(index)
                return Target.Place(position: isFromEnd ? .last : .first, number: number)
            }
            if isFromEnd, texts[index...].starts(with: ["next", "to"]) { return Target.Place(position: .last, number: 2) }
        }
        if texts[(unitIndex + 1)...].starts(with: ["before", "last"]) { return Target.Place(position: .last, number: 2) }
        // "Make the paragraph 18 points", and "make this word 18", are about something else.
        let before = unitIndex > 0 ? texts[unitIndex - 1] : "", next = texts[(unitIndex + 1)...].firstIndex { $0 != "number" }
        guard !tuning.wordsBeforeNamedUnit.contains(before), !texts[unitIndex].hasSuffix("s"), let next, next - unitIndex <= 2,
              let number = Int(texts[next]), number > 0, amount(before: unitIndex) == nil,
              next + 1 == texts.count || !tuning.measures.contains(texts[next + 1]) else { return nil }
        used.insert(next)
        return Target.Place(position: .first, number: number)
    }

    private func amount(before unitIndex: Int) -> Int? { (max(unitIndex - 2, 0)..<unitIndex).last { amount(at: $0) != nil } }

    /// "The last 3 words"
    mutating func count(of unit: Target.Unit) -> Int? {
        guard let unitIndex = index(of: unit.rawValue), let index = amount(before: unitIndex), let count = amount(at: index).flatMap({ Int(exactly: $0) }) else { return nil }
        used.insert(index)
        return count
    }

    /// The first number that counts nothing else, such as a size.
    var other: Double? { texts.indices.lazy.compactMap(amount).first ?? (texts.contains("twice") ? 2 : nil) }

    /// Whether the phrase says "a few words" or "some words", which can be any number.
    var isVague: Bool {
        texts.indices.contains { index in
            guard tuning.vagueAmounts.contains(texts[index]) else { return false }
            let next = texts[(index + 1)...].first { !["more", "of", "the"].contains($0) } ?? ""
            return tuning.counted.contains { next == $0 || next == $0 + "s" }
        }
    }

    /// Whether the phrase is about every one of the units, or of what they are in: "the first word of each paragraph".
    /// "Each" can also be about something else, as in "capitalize each word", which has no target.
    func isEach(_ target: Target) -> Bool {
        [target.unit.rawValue, target.container?.rawValue].contains { unit in
            guard let unit, let index = index(of: unit) else { return false }
            return ["every", "each", "all"].contains(texts[..<index].last { !["the", "single", "empty"].contains($0) })
        }
    }

    /// Whether the phrase names more than one place, such as "the first and last word", or "the last word and the next sentence".
    func hasOtherPlaces(besides target: Target) -> Bool {
        guard let unit = target.textUnit, unit != .document, let unitIndex = index(of: unit.rawValue) else { return false }
        let container = target.container.flatMap { index(of: $0.rawValue, from: unitIndex + 1) }
        let units = TextUnit.allCases.filter { $0 != .document }.map(\.rawValue) + ["letter"]
        func isPlace(_ text: String) -> Bool { ["last", "next", "previous"].contains(text) || Words.ordinal(text) != nil }
        let hasOtherUnit = texts.indices.contains { index in
            guard index != unitIndex, index != container, units.contains(where: { texts[index] == $0 || texts[index] == $0 + "s" }) else { return false }
            // "The letters of the next word" are the word.
            let isAllOfIt = index < unitIndex && texts[index].hasSuffix("s") && ["of", "in"].contains(texts[index + 1])
                && (index == 0 || !isPlace(texts[index - 1]) && amount(at: index - 1) == nil)
            return !isAllOfIt
        }
        if hasOtherUnit { return true }
        // "The first and last word", "this and the next word", or "this sentence and the next one".
        return texts.indices.contains { index in
            guard ["and", "or"].contains(texts[index]), let next = texts[(index + 1)...].first(where: { $0 != "the" }) else { return false }
            return isPlace(next) && texts[..<index].contains { isPlace($0) || ["this", "that", "current"].contains($0) }
        }
    }

    /// Whether a place such as "third" belongs to something that cannot be counted, as in "the third row".
    var hasUnusedPlace: Bool {
        texts.indices.contains { index in
            guard !used.contains(index), let number = Words.ordinal(texts[index]), number > 1 else { return false }
            let before = index > 0 ? texts[index - 1] : "", next = index + 1 < texts.count ? texts[index + 1] : ""
            // "A second" is a moment, and "second level heading" is a name.
            return !["a", "1"].contains(before) && next != "level"
        }
    }
}
