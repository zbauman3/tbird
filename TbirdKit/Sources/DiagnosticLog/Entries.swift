import Foundation

/// Something that was asked of the app, and what came of it.
public struct Attempt: Codable, Identifiable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        case worked, failed
        /// Neither, such as a question that waits for an answer.
        case other
    }

    public let id: UUID
    public let date: Date
    /// What belongs together, such as one open document. Only attempts with the same scope are
    /// connected with each other.
    public let scope: String
    /// What was asked, such as a spoken phrase.
    public let input: String
    public let status: Status
    /// A short, stable word for what came of it, such as "refused".
    public let result: String
    /// What the user was told.
    public let message: String
    /// How long it took.
    public let seconds: Double?
    public internal(set) var details: [String: String]

    public init(
        date: Date = .now, scope: String, input: String, status: Status, result: String, message: String,
        seconds: Double? = nil, details: [String: String] = [:]
    ) {
        id = UUID()
        self.date = date
        self.scope = scope
        self.input = input
        self.status = status
        self.result = result
        self.message = message
        self.seconds = seconds
        self.details = details
    }
}

/// One or more failed attempts in a row, and the next one that worked in the same scope. That one may
/// have nothing to do with the problem: nobody guesses.
public struct Problem: Codable, Identifiable, Hashable, Sendable {
    public let trigger: Attempt
    public internal(set) var failedRetries: [Attempt] = []
    public internal(set) var nextThatWorked: Attempt?
    /// From the trigger to `nextThatWorked`.
    public internal(set) var secondsUntilThen: Double?

    public var id: UUID { trigger.id }
    public var failures: [Attempt] { [trigger] + failedRetries }
}

/// Something that happened by itself, such as a microphone that was unplugged.
public struct AppEvent: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    public let title: String
    public let message: String?
    public let isError: Bool
    public internal(set) var details: [String: String]

    public init(date: Date = .now, title: String, message: String? = nil, isError: Bool = false, details: [String: String] = [:]) {
        id = UUID()
        self.date = date
        self.title = title
        self.message = message
        self.isError = isError
        self.details = details
    }
}
