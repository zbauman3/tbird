import Decisions
import EditorCore

/// The text a phrase is about: "the last 3 words of the paragraph".
public struct Target: Hashable, Sendable {
    public enum Unit: String, Hashable, Sendable, CaseIterable {
        case character, word, sentence, paragraph, document, line
        /// Something the editor cannot find by itself, such as "the word banana".
        case named
    }

    public enum Position: String, Hashable, Sendable, CaseIterable {
        case previous, current, next, first, last
    }

    public var unit: Unit
    public var position: Position?
    public var count: Int?
    /// Which one, counted from the first or last one: 3 for "the third word". Then `position` says from where.
    public var number: Int?
    /// For the first and last ones: what they are part of.
    public var container: TextUnit?
    /// Where that is, if it is not the one with the cursor: "the last word of the next paragraph".
    public var containerPlace: Place?

    /// Only the part of the unit on one side of the cursor: "the rest of the paragraph", or "up to the start of the sentence".
    public var rest: Direction?

    /// One of several units.
    public struct Place: Hashable, Sendable {
        public var position: Position
        /// See `Target.number`.
        public var number: Int?
    }

    /// `nil` for lines, which depend on the width of the window. The view moves the cursor by lines, and nothing else works with them.
    var textUnit: TextUnit? { TextUnit(rawValue: unit.rawValue) }

    /// "The last word" is the last one of the sentence, and so on up.
    private var usualContainer: TextUnit {
        switch unit {
        case .character: .word
        case .word: .sentence
        case .sentence: .paragraph
        case .paragraph, .document, .line, .named: .document
        }
    }

    /// Which units are meant. A count alone, as in "3 words", goes by `side`.
    func choice(countingFrom side: Position) -> UnitChoice {
        if let number { return .number(number, of: container ?? usualContainer, fromEnd: position == .last) }
        let count = min(max(count ?? 1, 1), 10_000)
        let position = position ?? (self.count == nil ? .current : side)
        return switch position == .current && count > 1 ? side : position {
        case .previous: .previous(count)
        case .next: .next(count)
        case .first: .first(count, of: container ?? usualContainer)
        case .last: .last(count, of: container ?? usualContainer)
        case .current: .current
        }
    }

    func steps(countingFrom side: Position) -> [VoiceStep] {
        guard let textUnit else { return [refusal] }
        if let rest { return [.run(.moveToEdge(rest, textUnit, extending: true)), .requireSelection] }
        let step = VoiceStep.run(.selectUnit(textUnit, unit == .document ? .current : choice(countingFrom: side)))
        guard let container, let containerPlace, let outer = Unit(rawValue: container.rawValue) else { return [step] }
        return Target(unit: outer, position: containerPlace.position, number: containerPlace.number).steps(countingFrom: .next) + [step]
    }

    /// Why the editor cannot use this target.
    var refusal: VoiceStep { unit == .named ? Self.namedRefusal : Self.linesRefusal }

    static let placeRefusal = VoiceStep.refuse("I can only find words, sentences, and paragraphs by number, as in “select the third word”.")
    static let restRefusal = VoiceStep.refuse("I can only do that from the cursor to the start or end of what it is in, as in “delete the rest of the paragraph”.")
    static let eachRefusal = VoiceStep.refuse("I can only change one place at a time. For the whole document, say “select all” first.")
    static let vagueRefusal = VoiceStep.refuse("How many? Say a number, as in “3 words” or “3 times”.")
    static let namedRefusal = VoiceStep.refuse("I can only do that with selected text. Say “select” and the words first.")
    static let linesRefusal = VoiceStep.refuse("I can only move by lines, as in “go down”. Try “sentence” or “paragraph”.")

    /// A short, stable form for tests and logs, such as "word last 3 of paragraph" and "word first number 3".
    var code: String {
        [unit.rawValue, rest.map { $0 == .forward ? "to end" : "to start" }, position?.rawValue, count.map(String.init), number.map { "number \($0)" },
         container.map { "of \($0.rawValue)" }, containerPlace?.position.rawValue, containerPlace?.number.map { "number \($0)" }].compactMap { $0 }.joined(separator: " ")
    }

    var description: String {
        if unit == .named { return "the named text" }
        if let rest { return "to the \(rest == .forward ? "end" : "start") of the \(unit.rawValue)" }
        let name = unit.rawValue, outer = containerPlace.map { Self.name($0) + " " } ?? "", container = container.map { " of the \(outer)\($0.rawValue)" } ?? ""
        if let position, number != nil { return "the \(Self.name(Place(position: position, number: number))) \(name)\(container)" }
        let number = count.map { $0 == 1 ? "" : "\($0) " } ?? ""
        let position = position.map { $0 == .current ? "this " : "the \($0.rawValue) " } ?? "the "
        return position + number + ((count ?? 1) == 1 ? name : name + "s") + container
    }
}

extension Target {
    /// How people name the part of a unit after or before the cursor.
    private static let restPhrases: [(Direction, [String])] = [
        (.forward, ["rest of", "to the end", "until the end", "till the end", "through the end", "from here on"] + around(["after", "below", "following"])),
        (.backward, ["to the start", "to the beginning", "until the start", "until the beginning"] + around(["before", "above"])),
    ]

    /// "Everything after the second paragraph" is another place, so only the cursor counts here.
    private static func around(_ words: [String]) -> [String] {
        words.flatMap { word in ["everything", "all", "all the text", "the text"].flatMap { all in ["this", "that", "here", "it", "the cursor"].map { "\(all) \(word) \($0)" } } }
    }

    static let restVocabulary = Set(restPhrases.flatMap(\.1).flatMap { WordPattern.prepared($0).words } + ["from"])

    /// The side of the cursor that a phrase is about, if it says so.
    static func rest(in words: Words) -> Direction? {
        restPhrases.first { $0.1.contains { WordPattern.prepared($0).firstMatch(in: words.texts) != nil } }?.0
    }

    /// "next", "3rd", or "2nd to last"
    private static func name(_ place: Place) -> String {
        guard let number = place.number.map(Words.ordinal) else { return place.position.rawValue }
        return place.position == .last ? number + " to last" : number
    }
}

/// The questions about targets, shared by all commands that use one.
public enum TargetQuestions {
    public static let unit = Question(id: "target.unit", prompt: "Which kind of text does the user name?", choices: [
        Choice(id: "character", meaning: "single letters or characters", phrases: ["character", "characters", "letter", "letters"]),
        Choice(id: "word", meaning: "a word or several words", phrases: ["word", "words"]),
        Choice(id: "sentence", meaning: "a sentence or several sentences", phrases: ["sentence", "sentences"]),
        Choice(id: "paragraph", meaning: "a paragraph or several paragraphs", phrases: ["paragraph", "paragraphs"]),
        Choice(id: "document", meaning: "the whole document, all the text", phrases: ["document", "everything", "all of it", "all text", "all the text", "select all", "delete all", "whole thing", "entire thing"]),
        Choice(id: "line", meaning: "a line or several lines", phrases: ["line", "lines"]),
        // Only language models can tell. No wording leads here.
        Choice(id: "named", meaning: "something else in the text that the user names, such as banana, the title, or the heading"),
    ])

    public static let position = Question(id: "target.position", prompt: "Which one does the user mean?", choices: [
        Choice(id: "previous", meaning: "the one before the cursor", phrases: ["previous", "prior", "preceding", "before", "back", "backward", "backwards"]),
        Choice(id: "current", meaning: "this one, where the cursor is", phrases: ["this", "current", "these", "whole", "entire"]),
        Choice(id: "next", meaning: "the one after the cursor", phrases: ["next", "following", "after", "forward", "forwards", "ahead"]),
        Choice(id: "first", meaning: "the first one of the sentence, paragraph, or document", phrases: ["first"]),
        Choice(id: "last", meaning: "the last one of the sentence, paragraph, or document", phrases: ["last", "final"]),
    ])

    public static let container = Question(id: "target.container", prompt: "Of what does the user want the first or last one?", choices: [
        Choice(id: "word", meaning: "of the word", phrases: ["of … word", "in … word"]),
        Choice(id: "sentence", meaning: "of the sentence", phrases: ["of … sentence", "in … sentence"]),
        Choice(id: "paragraph", meaning: "of the paragraph", phrases: ["of … paragraph", "in … paragraph"]),
        Choice(id: "document", meaning: "of the whole document", phrases: ["of … document", "in … document"]),
    ])

    public static let all = [unit, position, container]
    static let vocabulary = Set(all.flatMap(\.choices).flatMap(\.phrases).flatMap { WordPattern($0).words })
    /// Those that never start a command, unlike the verbs of "select all" and "delete all".
    static let names = vocabulary.subtracting(["select", "delete"])
}
