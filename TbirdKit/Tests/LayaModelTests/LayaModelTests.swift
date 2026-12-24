import Decisions
import Foundation
import Testing
@testable import LayaModel

/// Models are too large for git, so these tests need one that `tools/voice-model/build.sh` made.
private let folder = URL(filePath: #filePath).appending(path: "../../../../App/VoiceModels/Laya.layamodel").standardizedFileURL
private let hasModel = FileManager.default.fileExists(atPath: folder.path)

private let question = Question(id: "test", prompt: "Which kind of text?", choices: [
    Choice(id: "word", meaning: "a word or several words"), Choice(id: "line", meaning: "a line, or 3 lines"),
])

@Suite(.enabled(if: hasModel, "There is no trained model"), .serialized)
struct LayaModelTests {
    /// The expected tokens come from the `laya` Python package. If they differ, the model sees
    /// something else than what it was trained on.
    @Test(arguments: [
        ("delete the last word", [50281, 22122, 1953, 27, 6758, 2238, 273, 2505, 32, 50282, 50284, 3159, 27, 247, 3159, 390, 2067, 3000, 50284, 1386, 27, 247, 1386, 13, 390, 495, 3104, 50284, 642, 14, 8992, 27, 5293, 273, 841, 13, 390, 253, 2608, 1057, 417, 1333, 50282, 9819, 22619, 64, 12467, 1381, 346, 16435, 253, 1390, 3159, 986, 50282], [10, 18, 27]),
        ("Replace \"naïve café\" with\n12 résumés — it's OK/fine 🙂", [50281, 22122, 1953, 27, 6758, 2238, 273, 2505, 32, 50282, 50284, 3159, 27, 247, 3159, 390, 2067, 3000, 50284, 1386, 27, 247, 1386, 13, 390, 495, 3104, 50284, 642, 14, 8992, 27, 5293, 273, 841, 13, 390, 253, 2608, 1057, 417, 1333, 50282, 9819, 22619, 64, 12467, 1381, 346, 34435, 12114, 2072, 30180, 36241, 10632, 342, 61, 79, 805, 9568, 2204, 5069, 1905, 352, 434, 10826, 16, 32829, 42908, 986, 50282], [10, 18, 27]),
        ("don't you\\ever", [50281, 22122, 1953, 27, 6758, 2238, 273, 2505, 32, 50282, 50284, 3159, 27, 247, 3159, 390, 2067, 3000, 50284, 1386, 27, 247, 1386, 13, 390, 495, 3104, 50284, 642, 14, 8992, 27, 5293, 273, 841, 13, 390, 253, 2608, 1057, 417, 1333, 50282, 9819, 22619, 64, 12467, 1381, 346, 9903, 626, 368, 3353, 972, 986, 50282], [10, 18, 27]),
    ] as [(String, [Int32], [Int])])
    func inputMatchesTraining(text: String, tokens: [Int32], marks: [Int]) async throws {
        let input = try await LayaModel(contentsOf: folder).input(question, text)
        #expect(input.tokens == tokens)
        #expect(input.marks == marks)
    }

    /// How good the answers are is measured by `tools/voice-model/build.sh`, not here.
    @Test func answersWithAChoiceOrNone() async throws {
        let decision = try await LayaModel(contentsOf: folder).decide(question, about: "delete the last word")
        #expect(decision.choice == nil || question.choices.contains { $0.id == decision.choice })
        #expect((0.3...1).contains(decision.confidence))
    }
}

@Test func missingModelIsAnError() async {
    await #expect(throws: (any Error).self) { try await LayaModel(contentsOf: URL(filePath: "/nowhere")) }
}
