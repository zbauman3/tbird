import Decisions
import Foundation
import LayaModel
import VoiceCommands

// Connects the command tree with the training of voice models. See tools/voice-model/README.md.

let usage = """
    voice-model commands                       Lists every command with its wordings, as JSON
    voice-model questions <phrases>            Turns phrases into questions with answers, one JSON object per line
    voice-model score <model> <phrases>...     Shows how many phrases a model gets right, and which it does not
                                               (as in the app, listed wordings do not reach the model. MODEL_ONLY=1 sends them, too)
    voice-model ask <model> <phrase>           Shows how a model reads one phrase

    <model> is "keywords" or a model folder. <phrases> is a file in the format of the test phrases.
    """

struct CommandEntry: Codable {
    let path: String
    let title: String
    let meaning: String
    let phrases: [String]
}

func commands(_ node: CommandNode, _ path: [String] = []) -> [CommandEntry] {
    node.children.isEmpty
        ? [CommandEntry(path: path.joined(separator: "."), title: node.title, meaning: node.meaning, phrases: node.phrases)]
        : node.children.flatMap { commands($0, path + [$0.id]) }
}

/// The one place in this tool that knows which models exist.
func reader(_ name: String) async throws -> CommandReader {
    guard name != "keywords" else { return CommandReader() }
    let model = try await LayaModel(contentsOf: URL(filePath: name))
    try await model.warmUp()
    var tuning = VoiceTuning()
    tuning.knowsOnlyListedWords = false
    tuning.askBelow = model.settings.askBelow
    tuning.takesListedWordingsDirectly = ProcessInfo.processInfo.environment["MODEL_ONLY"] == nil
    return CommandReader(model: model, tuning: tuning)
}

func examples(_ path: String) throws -> [PhraseExample] {
    try PhraseExample.parse(String(contentsOfFile: path, encoding: .utf8))
}

func percent(_ part: Int, _ whole: Int) -> String { whole == 0 ? "-" : "\((100 * part + whole / 2) / whole)%" }

func describe(_ readings: [Reading]) -> String {
    readings.contains { !$0.isUnderstood } || readings.isEmpty ? "none" : readings.map(\.code).joined(separator: " ; ")
}

let arguments = Array(CommandLine.arguments.dropFirst())
let encoder = JSONEncoder()
encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]

switch (arguments.first, arguments.count) {
case ("commands", 1):
    print(String(decoding: try encoder.encode(commands(CommandTree.standard.root)), as: UTF8.self))
case ("questions", 2):
    for example in try examples(arguments[1]) {
        do {
            for item in try await example.answeredQuestions() { print(String(decoding: try encoder.encode(item), as: UTF8.self)) }
        } catch PhraseExample.Mismatch.commandCount(let phrase, let found) {
            // Commas and "and" can split a phrase in ways that the example does not expect.
            FileHandle.standardError.write(Data("skipped, because it splits into \(found) commands: \(phrase)\n".utf8))
        }
    }
case ("ask", 3):
    for reading in try await reader(arguments[1]).read(arguments[2]) {
        print(reading.code)
        for answer in reading.answers { print("  \(answer.question): \(answer.choice ?? "none") \(percent(Int(answer.confidence * 1000), 1000))") }
    }
case ("score", 3...):
    let reader = try await reader(arguments[1])
    for path in arguments.dropFirst(2) {
        var right = 0, rightButAsks = 0, sureWrong = 0, times: [Duration] = [], all = try examples(path)
        all.removeAll { $0.phrase.isEmpty }
        guard !all.isEmpty else {
            print("\(URL(filePath: path).lastPathComponent): no phrases")
            continue
        }
        for example in all {
            var readings: [Reading] = []
            times.append(try await ContinuousClock().measure { readings = try await reader.read(example.phrase) })
            let isRight = example.matches(readings), confidence = readings.map(\.confidence).min() ?? 1
            right += isRight ? 1 : 0
            // Doing nothing is never a dangerous mistake.
            let acts = !readings.isEmpty && readings.allSatisfy(\.isUnderstood) && !readings.contains { $0.code.hasPrefix("refused") }
            if isRight, acts, confidence < reader.tuning.askBelow { rightButAsks += 1 }
            if !isRight {
                if acts, confidence >= reader.tuning.askBelow { sureWrong += 1 }
                print("  \(acts && confidence >= reader.tuning.askBelow ? "✗" : "·") \(example.phrase)\n      expected \(example.codes.isEmpty ? "none" : example.codes.joined(separator: " ; "))\n      got      \(describe(readings))  \(percent(Int(confidence * 1000), 1000))")
            }
        }
        print("\(URL(filePath: path).lastPathComponent): \(right) of \(all.count) right (\(percent(right, all.count))). \(sureWrong) wrong without asking (✗). \(rightButAsks) right, but asks first. Typical time \(times.sorted()[times.count / 2].formatted(.units(allowed: [.milliseconds])))")
    }
default:
    print(usage)
    exit(arguments.isEmpty ? 0 : 1)
}
