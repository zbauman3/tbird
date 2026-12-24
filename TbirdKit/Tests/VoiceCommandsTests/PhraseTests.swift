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
