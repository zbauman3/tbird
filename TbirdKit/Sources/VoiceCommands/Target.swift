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
    /// For the first and last ones: what they are part of.
    public var container: TextUnit?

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
        return [.run(.selectUnit(textUnit, unit == .document ? .current : choice(countingFrom: side)))]
    }

    /// Why the editor cannot use this target.
    var refusal: VoiceStep { unit == .named ? Self.namedRefusal : Self.linesRefusal }

    static let namedRefusal = VoiceStep.refuse("I can only do that with selected text. Say “select” and the words first.")
    static let linesRefusal = VoiceStep.refuse("I can only move by lines, as in “go down”. Try “sentence” or “paragraph”.")

    /// A short, stable form for tests and logs, such as "word last 3 of paragraph".
    var code: String {
        [unit.rawValue, position?.rawValue, count.map(String.init), container.map { "of \($0.rawValue)" }].compactMap { $0 }.joined(separator: " ")
    }

    var description: String {
        if unit == .named { return "the named text" }
        let name = unit.rawValue
        let number = count.map { $0 == 1 ? "" : "\($0) " } ?? ""
        let position = position.map { $0 == .current ? "this " : "the \($0.rawValue) " } ?? "the "
        return position + number + ((count ?? 1) == 1 ? name : name + "s") + (container.map { " of the \($0.rawValue)" } ?? "")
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
}
