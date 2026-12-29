import Decisions

/// A phrase and what it should mean, as in the test phrases: `delete the last word => change.delete | word last`.
///
/// Training data uses the same format. It says nothing about any model, or about the questions that
/// are asked, so it stays useful when those change.
public struct PhraseExample: Hashable, Sendable {
    public let phrase: String
    /// One code for each command, as in `Reading.code`. Empty if the phrase must not be understood.
    public let codes: [String]

    /// Reads a file with one example per line. Empty lines and lines that start with "#" are skipped.
    public static func parse(_ file: String) throws -> [PhraseExample] {
        try file.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
            let parts = line.split(separator: " => ")
            guard parts.count == 2 else { throw ParseError(line: String(line)) }
            return PhraseExample(phrase: String(parts[0]), codes: parts[1] == "none" ? [] : parts[1].split(separator: " ; ").map(String.init))
        }
    }

    public struct ParseError: Error { public let line: String }

    /// Whether readings mean what the example says. How a phrase is refused does not matter, because
    /// models may see different reasons.
    public func matches(_ readings: [Reading]) -> Bool {
        // Nothing happens for what does not exist, either.
        let found = readings.contains { !$0.isUnderstood || codes.isEmpty && $0.path.first == "missing" } ? [] : readings.map(\.code)
        return found.count == codes.count && zip(found, codes).allSatisfy { found, expected in
            found == expected || (found.hasPrefix("refused") && expected.hasPrefix("refused"))
        }
    }

    /// The questions that the reader asks about this phrase, with the right answers. Found by reading
    /// the phrase with a model that knows them, so it follows any change to the tree or the reader.
    public func answeredQuestions(tree: CommandTree = .standard) async throws -> [AnsweredQuestion] {
        let parts = tree.split(phrase)
        guard codes.isEmpty || parts.count == codes.count else { throw Mismatch.commandCount(phrase: phrase, found: parts.count) }
        var result: [AnsweredQuestion] = []
        // A model has to answer "none of these" by itself, without help from the list of missing commands.
        var tree = tree
        tree.missing = []
        var tuning = VoiceTuning()
        tuning.knowsOnlyListedWords = false
        tuning.takesListedWordingsDirectly = false
        for (index, part) in parts.enumerated() {
            let teacher = Teacher(code: codes.isEmpty ? "none" : codes[index])
            guard let reading = try await CommandReader(tree: tree, model: teacher, tuning: tuning).read(part).first else { continue }
            guard reading.path == teacher.path else { throw Mismatch.unknownCommand(phrase: phrase, code: teacher.path.joined(separator: ".")) }
            result += await teacher.asked
        }
        return result
    }

    public enum Mismatch: Error {
        case commandCount(phrase: String, found: Int)
        case unknownCommand(phrase: String, code: String)
    }
}

public struct AnsweredQuestion: Codable, Hashable, Sendable {
    public let question: Question
    public let text: String
    /// `nil` if none of the choices fits.
    public let answer: String?
}

/// Answers from a code, and remembers what it was asked.
private actor Teacher: DecisionModel {
    nonisolated let name = "Teacher"
    nonisolated let path: [String]
    private let target: [Substring]
    private(set) var asked: [AnsweredQuestion] = []

    init(code: String) {
        let parts = code.replacing("refused ", with: "").split(separator: " | ")
        path = code == "none" || parts[0].hasPrefix("missing.") ? [] : parts[0].split(separator: ".").map(String.init)
        // Text and numbers come from the phrase itself. Only the target is asked for.
        target = parts.dropFirst().first { Target.Unit(rawValue: String($0.prefix { $0 != " " })) != nil }?.split(separator: " ") ?? []
    }

    func decide(_ question: Question, about text: String) -> Decision {
        let answer: String? = switch question.id {
        case TargetQuestions.unit.id: target.first.map(String.init)
        case TargetQuestions.position.id: target.first { Target.Position(rawValue: String($0)) != nil }.map(String.init)
        case TargetQuestions.container.id: target.firstIndex(of: "of").map { String(target[$0 + 1]) }
        default:
            // "command.change.style" asks for the third part of the path.
            path.dropFirst(question.id.split(separator: ".").count - 1).first
        }
        asked.append(AnsweredQuestion(question: question, text: text, answer: answer))
        return Decision(answer, confidence: 1)
    }
}
