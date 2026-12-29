import Decisions
import EditorCore
import Foundation
import SpokenText

/// The commands of command mode, as data.
public struct CommandTree: Sendable {
    public let root: CommandNode
    /// Wordings that can start a new command after "and".
    private let openings: [WordPattern]
    /// What people may ask for although it does not exist.
    var missing: [MissingCommand]

    init(_ branches: [CommandNode], missing: [MissingCommand] = []) {
        self.missing = missing
        root = .group("command", "Command", "Something a text editor can do", branches)
        openings = Set(root.allPhrases).map(WordPattern.prepared).filter { $0.words.first.map { !TargetQuestions.names.contains($0) } ?? false }
    }

    /// Every question the tree can ask, for training and testing models.
    public var questions: [Question] {
        func collect(_ node: CommandNode, _ path: [String]) -> [Question] {
            node.children.isEmpty ? [] : [node.question(path: path)] + node.children.flatMap { collect($0, path + [$0.id]) }
        }
        return collect(root, []) + TargetQuestions.all
    }

    /// What people say while they think, or about what just happened. It is never a command beside another one.
    private static let interjections = Set(Words("""
        um uh er hmm ah oh oops whoops ok okay alright no wait well so now sorry actually please hey thanks good great perfect
        """).texts)

    /// Splits "select the last sentence, then make it bold and italic" into its commands.
    func split(_ phrase: String) -> [String] {
        var parts: [String] = []
        for part in separated(phrase) {
            // "Whoops, undo" is one command. A model may know what the "whoops" is about.
            if let last = parts.last, Words(last).texts.allSatisfy(Self.interjections.contains) {
                parts[parts.count - 1] = last + ", " + part
            } else {
                parts.append(part)
            }
        }
        return parts
    }

    private func separated(_ phrase: String) -> [String] {
        // A period inside a number does not end anything.
        phrase.split(separator: /[.;!?]+(?:\s+|$)|\n/).flatMap { sentence -> [String] in
            let words = Words(String(sentence)), texts = words.texts
            var parts: [String] = [], start = 0, index = 1
            func part(to end: Int) -> String {
                let last = words.words[end - 1].range.upperBound
                return String(words.original[words.words[start].range.lowerBound..<last])
            }
            while index < texts.count {
                let isJoint = ["and", "then"].contains(texts[index])
                let hasComma = words.original[words.words[index - 1].range.upperBound..<words.words[index].range.lowerBound].contains(",")
                var next = index
                while next < texts.count, ["and", "then", "also"].contains(texts[next]) { next += 1 }
                if isJoint || hasComma && !(next == index && isReason(texts[start..<index], for: texts[next...])), next < texts.count,
                   texts[index..<next].contains("then") || startsCommand(Array(texts[next...])) && !(Self.names.contains(texts[next]) && endsInFreeText(texts[start..<index])) {
                    parts.append(part(to: index))
                    start = next
                    index = next
                }
                index += 1
            }
            // "Italic, and then" can end there if dictation mode comes next.
            var end = texts.count
            while end > start + 1, ["and", "then"].contains(texts[end - 1]) { end -= 1 }
            if start < end { parts.append(part(to: end)) }
            return parts
        }
    }

    /// Whether the first words only say what the others are about, as in "the last word is wrong, delete it".
    private func isReason(_ words: ArraySlice<String>, for command: ArraySlice<String>) -> Bool {
        let polite = Self.interjections.union(["can", "could", "would", "you", "just"])
        return !Set(command).isDisjoint(with: ["it", "that", "them"]) && !startsCommand(Array(words.drop(while: polite.contains)))
    }

    /// Openings that nobody uses for something to do, unlike "center". In "select black and white", they go on with the words
    /// to look for.
    private static let names = Set(NamedColor.text.map { $0.name.lowercased() } + Words("""
        title subtitle heading header body text list bullet bullets top bottom end start beginning left right up down back
        """).texts)

    /// Whether the last words of a command can be anything, as after "select" or "replace banana with".
    private func endsInFreeText(_ words: ArraySlice<String>) -> Bool {
        guard let verb = words.firstIndex(where: { ["select", "find", "replace", "swap"].contains($0) }) else { return false }
        let rest = words[(verb + 1)...]
        return ["replace", "swap"].contains(words[verb]) ? rest.contains("with") : !rest.isEmpty && TargetQuestions.vocabulary.isDisjoint(with: rest)
    }

    private func startsCommand(_ words: [String]) -> Bool {
        openings.contains { $0.firstMatch(in: words)?.lowerBound == 0 }
    }
}

/// What a phrase turned out to mean.
public struct Reading: Hashable, Sendable {
    public struct Answer: Hashable, Sendable {
        public let question: String
        public let choice: String?
        public let confidence: Double
    }

    public let phrase: String
    /// The nodes chosen, such as "change", "style", "bold".
    public internal(set) var path: [String] = []
    public internal(set) var title = ""
    public internal(set) var details = Details()
    public internal(set) var answers: [Answer] = []
    /// Whether the phrase uses only wordings from the tree, so that there is nothing to guess.
    public internal(set) var isListed = false
    /// Empty if the phrase was not understood.
    public internal(set) var steps: [VoiceStep] = []

    init(phrase: String) { self.phrase = phrase }

    init(marks: SpokenText, phrase: String) {
        self.phrase = phrase
        path = ["marks"] + marks.marks.map(\.id)
        title = "Add " + marks.marks.map(\.name).joined(separator: ", ")
        isListed = true
        steps = [.write(marks)]
    }

    /// A request for something that does not exist. Plain code found it, so no answer of a model counts.
    init(missing: MissingCommand, phrase: String) {
        self.phrase = phrase
        path = ["missing", missing.id]
        steps = [.refuse(missing.message)]
    }

    public var isUnderstood: Bool { !steps.isEmpty }

    /// Whether it was understood, but can never work.
    public var isRefused: Bool { steps.contains { if case .refuse = $0 { true } else { false } } }

    /// How sure the model was of its least certain answer. "None of these" is an answer too.
    public var confidence: Double { answers.map(\.confidence).min() ?? 1 }

    /// "Delete the last word"
    public var summary: String {
        if let direction = details.upOrDown {
            let count = details.target?.count ?? details.times, unit = details.target?.unit.rawValue ?? "line"
            return "\(title) \(direction == .backward ? "up" : "down")" + (count > 1 ? " \(count) \(unit)s" : details.target.map { " a \($0.unit.rawValue)" } ?? "")
        }
        if let target = details.target { return "\(title) \(target.description)" }
        // "Go to the end of" needs a target after it.
        return title.hasSuffix(" of") ? String(title.dropLast(3)) : title
    }

    /// A short, stable form for tests and logs, such as "change.delete | word last 3".
    /// "refused" means that it was understood, but can never work.
    public var code: String {
        guard isUnderstood else { return "none" }
        var parts = [(isRefused ? "refused " : "") + path.joined(separator: ".")]
        if let direction = details.upOrDown { parts.append(direction == .backward ? "up" : "down") }
        if let target = details.target { parts.append(target.code) }
        if let number = details.number { parts.append(number.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US")))) }
        if let text = details.text { parts.append("“\(text)”") }
        if let replacement = details.replacement { parts.append("“\(replacement)”") }
        return parts.joined(separator: " | ")
    }
}

/// Turns phrases into steps, by asking a model one question at a time. It never looks at the
/// document: whether a command applies is decided later (ADR-0017).
public struct CommandReader: Sendable {
    public var tree: CommandTree
    public var model: any DecisionModel
    public var tuning: VoiceTuning
    /// Punctuation and white space that can be said, in both modes.
    public var marks = MarkList.standard

    public init(tree: CommandTree = .standard, model: any DecisionModel = KeywordModel(), tuning: VoiceTuning = VoiceTuning()) {
        self.tree = tree
        self.model = model
        self.tuning = tuning
    }

    /// One reading for each command in the phrase, in order.
    public func read(_ phrase: String) async throws -> [Reading] {
        // Plain code finds marks, so they always work. Only a phrase with nothing else counts.
        if let text = marks.request(in: phrase) { return [Reading(marks: text, phrase: phrase)] }
        var result: [Reading] = []
        for part in tree.split(phrase) {
            let part = VoiceHints.misheardCommands[Words(part).texts] ?? part
            let listed = try await listedReading(of: part)
            let reading = if let listed { listed } else { try await readOne(part) }
            let missing = tree.missing.first { $0.explains(reading) }
            // In "I’m not happy with this paragraph, remove it", the first part only says why, and what "it" is.
            if missing == nil, let reason = result.last, !reason.isListed, reading.isListed, reason.path == reading.path, reading.details == Details() { continue }
            result.append(missing.map { Reading(missing: $0, phrase: part) } ?? reading)
        }
        return result
    }

    /// Reads a command that ends with asking for dictation mode, such as "make that bold, then dictation
    /// mode". Returns `nil` for anything else. "Select the word dictation" is only about a word.
    func readBeforeDictation(_ phrase: String) async throws -> [Reading]? {
        guard let command = VoiceControl.commandBeforeDictation(in: phrase) else { return nil }
        let readings = try await read(command.text)
        guard !readings.isEmpty, readings.allSatisfy({ $0.isUnderstood && !$0.isRefused }) else { return nil }
        let endsWithText = readings.last.map { $0.details.text != nil || $0.details.replacement != nil } ?? false
        return endsWithText && !command.isSeparate ? nil : readings
    }

    private func listedReading(of phrase: String) async throws -> Reading? {
        guard tuning.takesListedWordingsDirectly, !tuning.knowsOnlyListedWords else { return nil }
        let reading = try await CommandReader(tree: tree).readOne(phrase)
        return reading.isListed ? reading : nil
    }

    private func readOne(_ phrase: String) async throws -> Reading {
        var reading = Reading(phrase: phrase)
        var parent = tree.root, node = tree.root
        var known: Set<String> = [], isDirect = true
        // "Please select"
        let words = Words(phrase), firstWord = words.texts.first { !tuning.fillers.contains($0) }
        while !node.children.isEmpty {
            let certain = tuning.takesListedWordingsDirectly ? node.children.first { child in firstWord.map(child.firstWords.contains) == true }?.id ?? textToFind(in: words, node) : nil
            let answer = if let certain { certain } else {
                try await ask(node.question(path: reading.path, includingUntrained: tuning.knowsOnlyListedWords), about: phrase, &reading)
            }
            guard let next = node.child(answer) ?? node.child(node.otherwise) else { return reading }
            if answer == nil { isDirect = false }
            parent = node
            node = next
            known.formUnion(node.vocabulary)
            reading.path.append(node.id)
        }
        // The unknown words of "select the word banana" are what to look for.
        if tuning.knowsOnlyListedWords, let sibling = parent.child(node.searchSibling), Target.rest(in: words) == nil,
           !unknownWords(in: words, known.union(TargetQuestions.vocabulary)).isEmpty {
            node = sibling
            isDirect = false
            reading.path[reading.path.count - 1] = node.id
        }
        reading.title = node.title

        if node.hasReplacement {
            try await readReplacement(node, words, &reading)
        } else {
            if !node.textAfter.isEmpty { reading.details.text = capturedText(node.textAfter, words) }
            let rest = node.phrasesNameTarget ? words : words.without(node.phrases)
            var numbers = PhraseNumbers(rest, tuning)
            if node.usesTarget {
                reading.details.target = try await target(in: tuning.knowsOnlyListedWords ? rest.original : phrase, &numbers, side: Target.rest(in: rest), &reading)
            }
            if node.textAfter.isEmpty {
                reading.details.number = numbers.other
                // Doing something with another number, or in another place, would be wrong.
                if numbers.isVague { reading.steps = [Target.vagueRefusal]; return reading }
                if let target = reading.details.target, numbers.isEach(target) || numbers.hasOtherPlaces(besides: target) {
                    reading.steps = [Target.eachRefusal]
                    return reading
                }
                if numbers.hasUnusedPlace { reading.steps = [Target.placeRefusal]; return reading }
                if let target = reading.details.target { known.formUnion(target.rest == nil ? TargetQuestions.vocabulary : TargetQuestions.vocabulary.union(Target.restVocabulary)) }
                if tuning.knowsOnlyListedWords, let unknown = unknownWords(in: words, known).first {
                    reading.steps = [.refuse("I don’t know what “\(unknown)” means here.")]
                    return reading
                }
            }
        }
        if node.readsUpOrDown {
            let isUp = !Set(words.texts).isDisjoint(with: ["up", "above", "previous"]), isDown = !Set(words.texts).isDisjoint(with: ["down", "below", "next"])
            if isUp != isDown { reading.details.upOrDown = isUp ? .backward : .forward }
        }
        reading.steps = node.build?(reading.details) ?? []
        if let target = reading.details.target, target.rest != nil, target.position != nil || target.count != nil { reading.steps = [Target.restRefusal] }
        // For "select to the end of the sentence", the node itself is about the end.
        if var target = reading.details.target, target.rest != nil {
            target.rest = nil
            var details = reading.details
            details.target = target
            if node.build?(details) == reading.steps { reading.details = details }
        }
        if let number = reading.details.number, node.textAfter.isEmpty {
            var details = reading.details
            details.number = nil
            if node.build?(details) == reading.steps {
                // "One more column" is a column. The number of "words 2 through 4" would have no effect, but some wordings have
                // one that belongs to them, such as "heading 2".
                let isPartOfName = !node.vocabulary.isDisjoint(with: [number.formatted(.number.grouping(.never)), "twice"].filter(words.texts.contains))
                if number == 1 || isPartOfName { reading.details = details } else {
                    reading.steps = [.refuse("I don’t know what the \(number.formatted()) is for. Try it without the number.")]
                }
            }
        }
        if reading.isUnderstood, reading.details.target?.number != nil, !reading.steps.contains(where: \.usesNumber) { reading.steps = [Target.placeRefusal] }
        // Words to look for can be anything.
        let hasOnlyKnownWords = reading.details.text != nil || words.texts.allSatisfy { known.contains($0) || tuning.plainWords.contains($0) || PhraseNumbers.canCount($0, tuning) }
        reading.isListed = isDirect && reading.isUnderstood && !reading.isRefused && reading.confidence == 1 && hasOnlyKnownWords
        return reading
    }

    /// The child for words to look for, if a phrase has nothing else after the first word of a node. A model could take
    /// "gold statue" for a style, and "small table" for a table.
    private func textToFind(in words: Words, _ node: CommandNode) -> String? {
        let words = words.texts.filter { !tuning.fillers.contains($0) }, rest = words.dropFirst()
        guard !tuning.knowsOnlyListedWords, let first = words.first, node.firstWords.contains(first) else { return nil }
        let known = Set(node.allPhrases.flatMap { WordPattern.prepared($0).words }).union(TargetQuestions.vocabulary)
        return rest.isEmpty || rest.contains { known.contains($0) || Words.number($0) != nil } ? nil : node.otherwise
    }

    private func ask(_ question: Question, about text: String, _ reading: inout Reading) async throws -> String? {
        let decision = try await model.decide(question, about: text)
        // A model must pick from the list. Anything else counts as no answer.
        let choice = question.choices.contains { $0.id == decision.choice } ? decision.choice : nil
        reading.answers.append(Reading.Answer(question: question.id, choice: choice, confidence: decision.confidence))
        return choice
    }

    // MARK: Details

    private func target(in text: String, _ numbers: inout PhraseNumbers, side: Direction? = nil, _ reading: inout Reading) async throws -> Target? {
        // "Delete from here to the end" names no unit.
        guard let unit = try await ask(TargetQuestions.unit, about: text, &reading).flatMap(Target.Unit.init) ?? side.map({ _ in .document }) else { return nil }
        var target = Target(unit: unit)
        if let side, unit != .named {
            target.rest = side
            if unit == .document { return target }
        }
        if unit == .document || unit == .named { return target }
        if let place = target.textUnit.flatMap({ numbers.place(of: $0) }) {
            (target.position, target.number) = (place.position, place.number)
        } else {
            target.count = numbers.count(of: unit)
            target.position = try await ask(TargetQuestions.position, about: text, &reading).flatMap(Target.Position.init)
        }
        if target.rest != nil, target.position == .current { target.position = nil }
        if target.position == .first || target.position == .last {
            let container = try await ask(TargetQuestions.container, about: text, &reading).flatMap(TextUnit.init)
            // "The end of the last sentence" does not mean "of the sentence".
            let sizes = TextUnit.allCases
            if let container, let own = target.textUnit, sizes.firstIndex(of: container)! > sizes.firstIndex(of: own)! {
                target.container = container
                target.containerPlace = numbers.place(of: container, around: own)
            }
        }
        return target
    }

    /// Reads "replace A with B". A can be a target, "that", or words to look for.
    private func readReplacement(_ node: CommandNode, _ words: Words, _ reading: inout Reading) async throws {
        guard let joint = words.texts.firstIndex(of: "with"), joint > 0,
              let after = node.textAfter.compactMap({ WordPattern.prepared($0).firstMatch(in: words.texts)?.upperBound }).max(), after <= joint
        else { return }
        let isEnding = node.ending != nil && words.texts.last == node.ending && words.words.count > joint + 2
        let replacement = isEnding ? String(words.text(from: joint + 1).dropLast(words.text(from: words.words.count - 1).count)) : words.text(from: joint + 1)
        reading.details.replacement = cleaned(replacement).map(SpokenText.withCurlyApostrophes)
        guard after < joint else { return }
        let start = words.words[after].range.lowerBound, end = words.words[joint].range.lowerBound
        let subject = Words(String(words.original[start..<end]))
        if unknownWords(in: subject, TargetQuestions.vocabulary).isEmpty {
            var numbers = PhraseNumbers(subject, tuning)
            reading.details.target = try await target(in: subject.original, &numbers, &reading)
            // Words such as "that" stand for the selection.
            if reading.details.target != nil || subject.texts.allSatisfy(tuning.fillers.contains) { return }
        }
        reading.details.text = cleaned(subject.original)
    }

    private func unknownWords(in words: Words, _ known: Set<String>) -> [String] {
        words.texts.filter { !tuning.fillers.contains($0) && !known.contains($0) && !PhraseNumbers.canCount($0, tuning) }
    }

    private func capturedText(_ openings: [String], _ words: Words) -> String? {
        let ends = openings.compactMap { opening in
            WordPattern.prepared(opening).firstMatch(in: words.texts).map { ($0.upperBound, WordPattern.prepared(opening).count) }
        }
        guard let end = ends.max(by: { ($0.1, $0.0) < ($1.1, $1.0) })?.0 else { return nil }
        return cleaned(words.text(from: end))
    }

    /// Removes quotes, end punctuation, and openings such as "the word".
    private func cleaned(_ text: String) -> String? {
        let text = text.replacing(/^\s*(?:the\s+)?(?:word|words|phrase|text|heading)\s+(?=\S)/.ignoresCase(), with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t\n.,;!?\"“”‘’'"))
        return text.isEmpty ? nil : text
    }
}

extension VoiceStep {
    /// Whether it is about one of several units, such as the third word.
    fileprivate var usesNumber: Bool { if case .run(.selectUnit(_, .number), _) = self { true } else { false } }
}

extension Words {
    /// What is left without the best match of some wordings.
    fileprivate func without(_ wordings: [String]) -> Words {
        let matches = wordings.map { WordPattern.prepared($0).matchedIndices(in: texts) }
        guard let best = matches.max(by: { $0.count < $1.count }), !best.isEmpty else { return self }
        return Words(words.indices.filter { !best.contains($0) }.map { String(original[words[$0].range]) }.joined(separator: " "))
    }
}
