import Decisions
import EditorCore
import Foundation
import Testing
@testable import VoiceCommands

/// Checks every line of `Phrases/commands.txt`.
@Test func phrasesMeanWhatTheyShould() async throws {
    let url = try #require(Bundle.module.url(forResource: "commands", withExtension: "txt", subdirectory: "Phrases"))
    let reader = CommandReader()
    var count = 0
    for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
        let parts = line.components(separatedBy: " => ")
        try #require(parts.count == 2, "\(line)")
        let found = try await reader.read(parts[0]).map(\.code).joined(separator: " ; ")
        #expect(found == parts[1], "\(parts[0])")
        count += 1
    }
    #expect(count > 100)
}

/// tbird says "styles", but people also say the others (ADR-0043).
@Test(arguments: ["styles", "style", "formatting", "format"])
func everyWordForStylesWorks(word: String) async throws {
    for (phrase, code) in [
        ("clear", "change.clear"), ("clear the", "change.clear"), ("remove all", "change.clear"),
        ("copy", "change.copy-style.copy"), ("copy the", "change.copy-style.copy"),
        ("paste", "change.copy-style.paste"), ("paste the", "change.copy-style.paste"),
        ("copy without", "change.clipboard.copy-plain"), ("copy that without the", "change.clipboard.copy-plain"),
        ("paste without", "change.clipboard.plain"), ("paste without the", "change.clipboard.plain"),
    ] {
        let readings = try await CommandReader().read("\(phrase) \(word)")
        #expect(readings.map(\.code) == [code], "\(phrase) \(word)")
        // A trained model is not asked, so it cannot get these wrong.
        #expect(readings.allSatisfy { $0.isListed }, "\(phrase) \(word)")
    }
}

/// Remembers what it was offered, and never knows the answer.
private actor Curious: DecisionModel {
    let name = "Curious"
    var offered: Set<String> = []
    func decide(_ question: Question, about text: String) -> Decision {
        offered.formUnion(question.choices.map { "\(question.id).\($0.id)" })
        return Decision(question.choices.first { ["change", "clipboard"].contains($0.id) }?.id, confidence: 1)
    }
}

@Test func untrainedCommandsAreNotOfferedToTheModel() async throws {
    let tree = CommandTree([
        .group("change", "Change", "Change text", [
            .action("cut", "Cut", "Cut text", ["cut"]) { _ in [.clipboard(.cut)] },
            .action("new", "New", "A new command", ["do the new thing"], isUntrained: true) { _ in [.clipboard(.copy)] },
        ]),
    ])
    let model = Curious()
    var tuning = VoiceTuning()
    tuning.knowsOnlyListedWords = false
    let reader = CommandReader(tree: tree, model: model, tuning: tuning)
    _ = try await reader.read("put this away")
    #expect(await model.offered == ["command.change", "command.change.cut"])
    #expect(try await reader.read("do the new thing").map(\.code) == ["change.new"])
}

@Test func treeIsWellFormed() {
    let questions = CommandTree.standard.questions
    #expect(Set(questions.map(\.id)).count == questions.count)
    for question in questions {
        #expect(Set(question.choices.map(\.id)).count == question.choices.count, "\(question.id)")
        for choice in question.choices {
            #expect(!choice.meaning.isEmpty, "\(question.id).\(choice.id)")
            // Only language models can tell that something is named.
            #expect(!choice.phrases.isEmpty || choice.id == "named", "\(question.id).\(choice.id)")
        }
    }
}

/// Turning a phrase into training questions has to ask what the reader asks, with the right answers.
@Test func trainingQuestionsFollowTheTree() async throws {
    let example = try #require(try PhraseExample.parse("chuck the last word of the paragraph => change.delete | word last of paragraph").first)
    let asked = try await example.answeredQuestions()
    #expect(asked.map(\.question.id) == ["command", "command.change", "target.unit", "target.position", "target.container"])
    #expect(asked.map(\.answer) == ["change", "delete", "word", "last", "paragraph"])
    let other = try #require(try PhraseExample.parse("good morning => none").first)
    #expect(try await other.answeredQuestions().map(\.answer) == [nil])
}

/// Always gives the same answers, and is sure of them.
private struct Stubborn: DecisionModel {
    let name = "Stubborn"
    let answers: [String: String]
    func decide(_ question: Question, about text: String) -> Decision { Decision(answers[question.id], confidence: 1) }
}

/// Whatever a model says, "select" is about selecting, and words that mean nothing else are words to look for.
@Test(arguments: ["gold statue", "small table", "large fat man", "red car"])
func selectingNamedTextNeedsNoModel(text: String) async throws {
    var tuning = VoiceTuning()
    tuning.knowsOnlyListedWords = false
    let model = Stubborn(answers: ["command": "change", "command.change": "table", "command.change.table": "delete-table", "command.select": "extend"])
    for phrase in ["select \(text)", "Select \(text).", "please select \(text)"] {
        let readings = try await CommandReader(model: model, tuning: tuning).read(phrase)
        #expect(readings.map(\.code) == ["select.search | “\(text)”"])
    }
    // Here, the model has a say.
    let others = try await CommandReader(model: model, tuning: tuning).read("small table")
    #expect(others.first?.path.first == "change")
}

/// People say why they want something, and then what.
@Test(arguments: [
    ("I'm not happy with this paragraph, remove it", ["change.delete | paragraph current"]),
    ("not happy with it, remove it", ["change.delete"]), ("not happy with this, remove", ["change.delete"]),
    // Said outright, or with more to it.
    ("delete it, and delete it", ["change.delete", "change.delete"]),
    ("I'm not happy with this paragraph, delete the next word", ["change.delete | paragraph current", "change.delete | word next"]),
])
func reasonsAreNotCommands(phrase: String, codes: [String]) async throws {
    let isAboutParagraph = phrase.contains("paragraph")
    let model = Stubborn(answers: ["command": "change", "command.change": "delete", "target.unit": isAboutParagraph ? "paragraph" : "", "target.position": "current"])
    var tuning = VoiceTuning()
    tuning.knowsOnlyListedWords = false
    #expect(try await CommandReader(model: model, tuning: tuning).read(phrase).map(\.code) == codes)
}

/// Models only know what exists, so they take a request for something else for the closest command.
@Test(arguments: [
    ("make that 3 points bigger", "size", "points", "refused missing.size-step"),
    ("I want these letters much heavier", "size", "points", "refused missing.weight"),
    ("give me loose letter spacing", "line-spacing", "single", "refused missing.letter-spacing"),
    ("put this into small caps", "case", "lower", "refused missing.small-caps"),
    // These exist.
    ("I'd like a size of 18", "size", "points", "change.size.points | 18"),
    ("make the gap between lines smaller", "line-spacing", "single", "change.line-spacing.single"),
])
func missingCommandsAreRefused(phrase: String, branch: String, choice: String, code: String) async throws {
    let model = Stubborn(answers: ["command": "change", "command.change": branch, "command.change.\(branch)": choice])
    var tuning = VoiceTuning()
    tuning.knowsOnlyListedWords = false
    let readings = try await CommandReader(model: model, tuning: tuning).read(phrase)
    #expect(readings.map(\.code) == [code])
}

/// They are for people. A model still has to learn that nothing fits.
@Test(arguments: ["none", "refused missing.size-step"])
func missingCommandsTrainAsNone(code: String) async throws {
    let example = try #require(try PhraseExample.parse("make it 3 points bigger => \(code)").first)
    #expect(try await example.answeredQuestions().map(\.answer) == [nil])
}

/// A model that knows nothing, and counts how often it is asked.
private actor Clueless: DecisionModel {
    nonisolated let name = "Clueless"
    private(set) var questions = 0
    func decide(_ question: Question, about text: String) -> Decision {
        questions += 1
        return Decision(nil, confidence: 0.4)
    }
}

@Test(arguments: [
    ("delete the last word", true), ("please make it bold", true), ("find New York", true), ("select banana", true),
    // These need a model: other words, text to look for that was not announced, and nothing listed.
    ("I'd like the last word gone", false), ("delete banana", false), ("grab banana", false), ("chuck it", false),
])
func listedWordingsSkipTheModel(phrase: String, isListed: Bool) async throws {
    let model = Clueless()
    var tuning = VoiceTuning()
    tuning.knowsOnlyListedWords = false
    let readings = try await CommandReader(model: model, tuning: tuning).read(phrase)
    let asked = await model.questions
    #expect((asked == 0) == isListed)
    #expect(readings.allSatisfy(\.isUnderstood) == isListed)
    // An unsure "none of these" counts as unsure.
    if !isListed { #expect(readings[0].confidence == 0.4) }
}

/// Every phrase in the tree has to lead to its own node, and not to another one.
@Test func everyWordingReachesItsNode() async throws {
    let reader = CommandReader()
    func check(_ node: CommandNode, _ path: [String]) async throws {
        for child in node.children { try await check(child, path + [child.id]) }
        // On their own, these mean something else: "green" is a color for letters, not a highlight.
        guard node.children.isEmpty, path.dropLast() != ["change", "highlight"] else { return }
        for phrase in node.phrases {
            let spoken = phrase.replacingOccurrences(of: " … ", with: " the ")
            let reading = try await reader.read(spoken).first
            #expect(reading?.path == path, "\(spoken): \(reading?.path.joined(separator: ".") ?? "")")
            #expect((reading?.confidence ?? 0) == 1, "\(spoken) is ambiguous")
        }
    }
    try await check(CommandTree.standard.root, [])
}
