import Foundation
import Observation

/// Remembers what was asked of an app, what went wrong, and what happened, in one file.
///
/// It knows nothing about the app. Everything stays on this Mac, unless someone exports it.
/// Each entry is written right away, so that the last one before a crash is there, too.
@MainActor @Observable
public final class DiagnosticLog {
    public struct Limits: Sendable {
        public var attempts = 500
        /// Problems have their own list, so that attempts that worked do not push them out.
        public var problems = 500
        public var events = 500
        /// After this many failures in a row, a new problem starts.
        public var failuresPerProblem = 20

        public init() {}
    }

    /// The oldest entry is first in all of these.
    public private(set) var attempts: [Attempt] = []
    public private(set) var problems: [Problem] = []
    public private(set) var events: [AppEvent] = []
    /// Why the log is not being saved, or could not be read.
    public private(set) var failure: String?

    private let limits: Limits
    /// Added to the details of each entry, such as the version of the app.
    private let context: [String: String]
    @ObservationIgnored private let file: LogFile?

    /// Without `url`, nothing is saved.
    public init(url: URL?, context: [String: String] = [:], limits: Limits = Limits()) {
        self.limits = limits
        self.context = context
        file = url.map(LogFile.init)
        do {
            guard let contents = try file?.read() else { return }
            attempts = contents.attempts
            problems = contents.problems
            events = contents.events
        } catch {
            failure = "The earlier log could not be read, and was put aside: \(error.localizedDescription)"
        }
    }

    public func add(_ attempt: Attempt) {
        let attempt = attempt.adding(context)
        attempts.append(attempt)
        attempts.keepLast(limits.attempts)
        switch attempt.status {
        case .failed:
            if let last = problems.lastIndex(where: { $0.trigger.scope == attempt.scope }), problems[last].nextThatWorked == nil,
               problems[last].failures.count < limits.failuresPerProblem {
                problems[last].failedRetries.append(attempt)
            } else {
                problems.append(Problem(trigger: attempt))
                problems.keepLast(limits.problems)
            }
        case .worked:
            for index in problems.indices where problems[index].trigger.scope == attempt.scope && problems[index].nextThatWorked == nil {
                problems[index].nextThatWorked = attempt
                problems[index].secondsUntilThen = attempt.date.timeIntervalSince(problems[index].trigger.date)
            }
        case .other: break
        }
        save()
    }

    public func add(_ event: AppEvent) {
        events.append(event.adding(context))
        events.keepLast(limits.events)
        save()
    }

    /// The problem that a failed attempt belongs to.
    public func problem(with attempt: Attempt) -> Problem? {
        problems.last { problem in problem.failures.contains { $0.id == attempt.id } }
    }

    /// Everything as one JSON file, to send to someone.
    public func exported(at date: Date = .now) throws -> Data {
        var contents = contents
        contents.exported = date
        contents.system = ProcessInfo.processInfo.operatingSystemVersionString
        contents.app = context
        return try contents.encoded(readable: true)
    }

    /// Waits until everything is written. Call it before the app quits.
    public func finishSaving() { file?.finish() }

    private var contents: LogContents { LogContents(attempts: attempts, problems: problems, events: events) }

    private func save() {
        file?.write(contents) { [weak self] error in
            let message = error.map { "The log could not be saved: \($0)" }
            Task { @MainActor in
                // Keep a message about reading, because saving works again after that.
                if let self, message != nil { self.failure = message }
            }
        }
    }
}

extension Array {
    fileprivate mutating func keepLast(_ limit: Int) {
        if count > limit { removeFirst(count - limit) }
    }
}

extension Attempt {
    fileprivate func adding(_ context: [String: String]) -> Attempt {
        var copy = self
        copy.details.merge(context) { own, _ in own }
        return copy
    }
}

extension AppEvent {
    fileprivate func adding(_ context: [String: String]) -> AppEvent {
        var copy = self
        copy.details.merge(context) { own, _ in own }
        return copy
    }
}
