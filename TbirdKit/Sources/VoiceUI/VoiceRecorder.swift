import DiagnosticLog
import Foundation
import Observation
import VoiceCommands

/// Writes what happens with voice into a diagnostic log. This is the only place that knows both.
///
/// It keeps commands, never dictated text. Commands can contain words of the user, as in "find banana".
@MainActor @Observable
public final class VoiceRecorder {
    public let log: DiagnosticLog
    /// The document that listens now, to show live what it hears.
    public private(set) var listening: VoiceSession?

    public init(log: DiagnosticLog) { self.log = log }

    /// Records everything that a document reports from now on.
    public func follow(_ voice: VoiceSession) {
        let scope = UUID().uuidString
        voice.report = { [weak self, weak voice] event in
            guard let self else { return }
            switch event {
            case .startedListening(let withMicrophone):
                listening = voice
                log.add(AppEvent(title: "Started listening", details: ["microphone": withMicrophone ? "on" : "off", "document": scope]))
            case .stoppedListening:
                if listening === voice { listening = nil }
                log.add(AppEvent(title: "Stopped listening", details: ["document": scope]))
            case .failed(let reason):
                log.add(AppEvent(title: "Speech stopped working", message: reason, isError: true, details: ["document": scope]))
            case .command(let entry):
                log.add(Attempt(entry, scope: scope))
            }
        }
    }
}

extension Attempt {
    init(_ entry: VoiceSession.LogEntry, scope: String) {
        var details = [
            "mode": entry.mode.rawValue,
            "source": entry.isSpoken ? "microphone" : "simulated",
        ]
        if !entry.commands.isEmpty {
            details["command"] = entry.commands.map(\.code).joined(separator: " ; ")
            details["confidence"] = Self.percent(entry.commands.map(\.confidence).min() ?? 1)
            details["steps"] = entry.commands.flatMap(\.answers)
                .map { "\($0.question): \($0.choice ?? "none") \(Self.percent($0.confidence))" }.joined(separator: "\n")
            details["model"] = entry.model
        }
        details["answer to"] = entry.answers
        let status: Status = entry.outcome.isProblem ? .failed : entry.outcome == .done ? .worked : .other
        self.init(
            date: .now, scope: scope, input: entry.phrase, status: status, result: entry.outcome.rawValue, message: entry.feedback.message,
            seconds: entry.duration / .seconds(1), details: details)
    }

    private static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "en_US")))
    }
}
