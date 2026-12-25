import CoreML
import Decisions
import Foundation

/// Answers questions with Laya, a small decision model that runs on this Mac.
///
/// It reads a folder that `tools/voice-model` makes, with `settings.json`, `tokenizer.json`, and the
/// network. Everything that training decides is in there, so a retrained model needs no new code.
public actor LayaModel: DecisionModel {
    public struct Settings: Codable, Sendable {
        /// Has to be one of `supportedFormats`. Add one when the files or the way of asking change.
        /// 1 has a network for a single length. 2 has a function for each length, such as "length128".
        public var format: Int
        public var name: String
        /// Makes the confidence honest. Found during training.
        public var temperature: Double
        /// Below this confidence, the user should be asked.
        public var askBelow: Double
        /// The extra choice for when none of the others fits, as "name: meaning".
        public var noMatch: String
        /// The lengths that the network accepts, from short to long.
        public var lengths: [Int]
        /// How much of the length the question may take.
        public var questionLimit: Int
    }

    public enum Failure: LocalizedError {
        case unsupportedFormat(Int)
        case questionTooLong(String)
        case badOutput

        public var errorDescription: String? {
            switch self {
            case .unsupportedFormat(let format): "This voice model has format \(format), which this version cannot read."
            case .questionTooLong(let id): "The question “\(id)” is too long for the voice model."
            case .badOutput: "The voice model gave no answer."
            }
        }
    }

    public static let supportedFormats = 1...2
    public static let fileExtension = "layamodel"

    public nonisolated let name: String
    public nonisolated let settings: Settings
    /// The network for each length. Short ones answer much faster, but each has its own copy of the weights in memory.
    private let networks: [Int: MLModel]
    private let tokenizer: Tokenizer
    /// Questions repeat all the time, so their tokens are kept.
    private var prepared: [Question: PreparedQuestion] = [:]
    /// People say the same things over and over, and the answer to the same question never changes.
    private var known: [Asked: Decision] = [:]
    private static let knownLimit = 2_000

    private struct PreparedQuestion { let tokens: [Int32], marks: [Int] }
    private struct Asked: Hashable { let question: Question, text: String }

    public init(contentsOf folder: URL) async throws {
        settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: folder.appending(path: "settings.json")))
        guard Self.supportedFormats.contains(settings.format) else { throw Failure.unsupportedFormat(settings.format) }
        name = settings.name
        tokenizer = try Tokenizer(contentsOf: folder.appending(path: "tokenizer.json"))
        var networks: [Int: MLModel] = [:]
        for length in settings.lengths {
            let configuration = MLModelConfiguration()
            // The Neural Engine takes minutes to prepare a network of this size, and the GPU is fast enough.
            configuration.computeUnits = .cpuAndGPU
            if settings.format >= 2 { configuration.functionName = "length\(length)" }
            networks[length] = try await MLModel.load(contentsOf: folder.appending(path: "network.mlmodelc"), configuration: configuration)
        }
        self.networks = networks
    }

    /// The first answer for each length is slow. Asking for one early hides that.
    public func warmUp() throws {
        for length in settings.lengths { _ = try scores([tokenizer.start], length: length) }
    }

    public func decide(_ question: Question, about text: String) async throws -> Decision {
        let asked = Asked(question: question, text: text)
        if let decision = known[asked] { return decision }
        let decision = try answer(question, about: text)
        if known.count >= Self.knownLimit { known = [:] }
        known[asked] = decision
        return decision
    }

    private func answer(_ question: Question, about text: String) throws -> Decision {
        let (tokens, marks) = try input(question, text)
        guard let length = settings.lengths.first(where: { $0 >= tokens.count }) else { throw Failure.questionTooLong(question.id) }
        let scores = try scores(tokens, length: length)
        let weights = marks.map { Double(scores[$0]) / settings.temperature }
        guard let highest = weights.max(), highest.isFinite else { throw Failure.badOutput }
        let odds = weights.map { exp($0 - highest) }, total = odds.reduce(0, +)
        let best = weights.firstIndex(of: highest)!
        // The one after the last choice means that none of them fits.
        return Decision(best < question.choices.count ? question.choices[best].id : nil, confidence: odds[best] / total)
    }

    /// The same layout as the `laya` package: the question, the choices with a mark before each, and
    /// the text as JSON.
    func input(_ question: Question, _ text: String) throws -> (tokens: [Int32], marks: [Int]) {
        let head = try prepare(question)
        let state = try tokenizer.tokens("{\"voice_command\": \(String(decoding: JSONEncoder.plain.encode(text), as: UTF8.self))}")
        let room = max(0, (settings.lengths.last ?? 0) - head.tokens.count - 1)
        return (head.tokens + state.prefix(room) + [tokenizer.separator], head.marks)
    }

    private func prepare(_ question: Question) throws -> PreparedQuestion {
        if let known = prepared[question] { return known }
        var tokens = [tokenizer.start] + tokenizer.tokens("choice question: " + question.prompt) + [tokenizer.separator]
        var marks: [Int] = []
        for choice in question.choices.map({ "\($0.id): \($0.meaning)" }) + [settings.noMatch] {
            marks.append(tokens.count)
            tokens += [tokenizer.mask] + tokenizer.tokens(" " + choice)
        }
        tokens.append(tokenizer.separator)
        guard tokens.count <= settings.questionLimit else { throw Failure.questionTooLong(question.id) }
        let result = PreparedQuestion(tokens: tokens, marks: marks)
        prepared[question] = result
        return result
    }

    private func scores(_ tokens: [Int32], length: Int) throws -> [Float] {
        let padded = tokens + Array(repeating: tokenizer.padding, count: length - tokens.count)
        let input = try MLDictionaryFeatureProvider(dictionary: ["tokens": MLMultiArray(MLShapedArray(scalars: padded, shape: [1, length]))])
        guard let output = try networks[length]?.prediction(from: input).featureValue(for: "scores")?.multiArrayValue else { throw Failure.badOutput }
        return MLShapedArray<Float>(output).scalars
    }
}

extension JSONEncoder {
    fileprivate static var plain: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return encoder
    }
}
