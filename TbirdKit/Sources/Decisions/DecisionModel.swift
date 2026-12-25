/// Picks one of several choices for a piece of text.
///
/// This module knows nothing about documents, speech, or any particular model, so it can be reused.
/// A model can run inside the app, in another process, or on a server. Whoever asks cannot tell.
///
/// The contract:
/// - The answer is one of the question's choices, or `nil` if none of them fits.
/// - `confidence` goes from 0 to 1. Whoever asks decides what is sure enough.
/// - A question holds everything the model may use. Earlier questions never change an answer.
/// - Throwing means that the model could not answer at all, such as when it is not running.
public protocol DecisionModel: Sendable {
    /// A name for logs, including the version if there is one.
    var name: String { get }
    func decide(_ question: Question, about text: String) async throws -> Decision
}

public struct Question: Codable, Hashable, Sendable {
    /// Stays the same when the wording changes, so that training data keeps working.
    public var id: String
    public var prompt: String
    public var choices: [Choice]

    public init(id: String, prompt: String, choices: [Choice]) {
        self.id = id
        self.prompt = prompt
        self.choices = choices
    }
}

public struct Choice: Codable, Hashable, Sendable {
    public var id: String
    /// What the choice means, in plain words. Language models go by this.
    public var meaning: String
    /// Typical wordings. Keyword matching goes by these, and training data can start from them.
    /// See `WordPattern` for the format.
    public var phrases: [String]

    public init(id: String, meaning: String, phrases: [String] = []) {
        self.id = id
        self.meaning = meaning
        self.phrases = phrases
    }
}

public struct Decision: Codable, Hashable, Sendable {
    /// `nil` if none of the choices fits.
    public var choice: String?
    public var confidence: Double

    public init(_ choice: String?, confidence: Double) {
        self.choice = choice
        self.confidence = confidence
    }
}
