import EditorCore
import Foundation
import Observation

/// Voice for one document: it takes in phrases, and dictates or runs commands.
///
/// This is the only way in for speech. A microphone and the developer tool for typing phrases both
/// deliver phrases through the stream given to `startListening`, so they behave exactly alike.
@MainActor @Observable
public final class VoiceSession {
    public struct Feedback: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case done
            /// The command was clear, but does not apply right now. Nothing changed.
            case refused
            case notUnderstood
            /// Waits for yes or no.
            case question
            case info
        }

        public let kind: Kind
        public let message: String
    }

    /// One phrase and what came of it.
    public struct LogEntry: Identifiable, Hashable, Sendable {
        public let id: Int
        public let mode: VoiceMode
        public let phrase: String
        public internal(set) var readings: [Reading] = []
        public internal(set) var feedback: Feedback

        /// The phrase and its meaning, in the format of the test phrases.
        public var testLine: String {
            "\(phrase) => \(readings.isEmpty ? "none" : readings.map(\.code).joined(separator: " ; "))"
        }
    }

    /// Where phrases come from. It is called each time listening starts.
    public typealias Source = @MainActor () -> AsyncThrowingStream<String, any Error>

    public var mode: VoiceMode = .writing {
        didSet { if mode != oldValue { pending = nil } }
    }
    public private(set) var isListening = false
    public private(set) var feedback: Feedback?
    public private(set) var log: [LogEntry] = []
    /// The last thing heard.
    public private(set) var lastPhrase: String?

    @ObservationIgnored public var reader: CommandReader
    /// Provides the reader to use, if it can change or takes time to load. Called when listening
    /// starts and before each command, so it has to be quick once the reader is there.
    @ObservationIgnored public var prepareReader: (() async throws -> CommandReader)?
    /// Cut, copy, and paste belong to the text view. Returns `false` if it did nothing.
    @ObservationIgnored public var runClipboardAction: (ClipboardAction) -> Bool = { _ in false }

    @ObservationIgnored private let editor: EditorSession
    @ObservationIgnored private let source: Source
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// Commands that wait for the user to say yes.
    @ObservationIgnored private var pending: [Reading]?
    @ObservationIgnored private var lastReadings: [Reading] = []

    public init(editor: EditorSession, reader: CommandReader = CommandReader(), source: @escaping Source) {
        self.editor = editor
        self.reader = reader
        self.source = source
    }

    // MARK: Listening

    public func startListening() {
        guard !isListening else { return }
        isListening = true
        feedback = nil
        let phrases = source()
        if prepareReader != nil { Task { [weak self] in await self?.getReady() } }
        listening = Task { [weak self] in
            do {
                for try await phrase in phrases {
                    guard let self, self.isListening, !Task.isCancelled else { return }
                    await self.receive(phrase)
                }
                self?.finishListening()
            } catch {
                self?.feedback = Feedback(kind: .info, message: "Voice stopped: \(error.localizedDescription)")
                self?.finishListening()
            }
        }
    }

    /// Loads the reader early, so that the first command does not have to wait for it.
    private func getReady() async {
        let waiting = Feedback(kind: .info, message: "Getting ready for commands…")
        feedback = waiting
        do {
            if let prepareReader { reader = try await prepareReader() }
            if feedback == waiting { feedback = nil }
        } catch {
            feedback = Feedback(kind: .info, message: "Commands are not working: \(error.localizedDescription)")
        }
    }

    public func stopListening() {
        listening?.cancel()
        finishListening()
    }

    private func finishListening() {
        listening = nil
        isListening = false
        pending = nil
    }

    // MARK: Phrases

    /// Handles one finished phrase. Phrases have to come one after the other.
    func receive(_ phrase: String) async {
        let phrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return }
        lastPhrase = phrase
        let spokenIn = mode
        var readings: [Reading] = []
        let result: Feedback
        if let control = VoiceControl.matching(phrase, in: mode, isAsking: pending != nil) {
            result = run(control)
        } else if mode == .writing {
            dictate(phrase)
            result = Feedback(kind: .done, message: "Wrote “\(phrase)”")
        } else {
            pending = nil
            do {
                if let prepareReader { reader = try await prepareReader() }
                readings = try await reader.read(phrase)
                result = decide(on: readings)
            } catch {
                result = Feedback(kind: .info, message: "Commands are not working: \(error.localizedDescription)")
            }
        }
        feedback = result
        log.append(LogEntry(id: (log.last?.id ?? 0) + 1, mode: spokenIn, phrase: phrase, readings: readings, feedback: result))
        if log.count > 500 { log.removeFirst() }
    }

    private func run(_ control: VoiceControl) -> Feedback {
        let waiting = pending
        pending = nil
        switch control {
        case .yes:
            return perform(waiting ?? [])
        case .no, .cancel:
            return Feedback(kind: .info, message: waiting == nil ? "Nothing to cancel." : "Canceled.")
        case .again:
            if lastReadings.isEmpty { return Feedback(kind: .refused, message: "There is nothing to repeat.") }
            return decide(on: lastReadings)
        case .help:
            return Feedback(kind: .info, message: "Try “go to the end”, “select last word”, “bold”, “delete that”, or “undo”. Say “start writing” to dictate.")
        case .startWriting:
            mode = .writing
            return Feedback(kind: .info, message: "Writing. Say “start commands” to edit.")
        case .startCommands:
            mode = .command
            return Feedback(kind: .info, message: "Commands. Say “start writing” to dictate.")
        case .stopListening:
            stopListening()
            return Feedback(kind: .info, message: "Stopped listening.")
        }
    }

    /// Adds text at the cursor, with a space before it where one is missing.
    private func dictate(_ phrase: String) {
        let before = editor.document.text(before: editor.selection.lowerBound)
        let needsSpace = before.map { !$0.isWhitespace && !"([{“‘\"".contains($0) } ?? false
        let isPunctuation = phrase.first.map { ".,;:!?)]}”’".contains($0) } ?? false
        // Each phrase is its own step when undoing.
        editor.endTyping()
        editor.perform(.insertText((needsSpace && !isPunctuation ? " " : "") + phrase))
        editor.endTyping()
    }

    // MARK: Commands

    private func decide(on readings: [Reading]) -> Feedback {
        guard !readings.isEmpty, readings.allSatisfy(\.isUnderstood) else {
            // Doing half of what was asked would be confusing.
            return Feedback(kind: .notUnderstood, message: "I didn’t understand that. Say “what can I say?” for ideas.")
        }
        let isUnsure = readings.contains { $0.confidence < reader.tuning.askBelow }
        if isUnsure || readings.contains(where: \.deletesDocument) {
            pending = readings
            return Feedback(kind: .question, message: readings.map(\.summary).joined(separator: ", then ") + "? Say yes or no.")
        }
        return perform(readings)
    }

    private func perform(_ readings: [Reading]) -> Feedback {
        lastReadings = readings
        for reading in readings {
            for step in reading.steps {
                if let refusal = perform(step) { return Feedback(kind: .refused, message: refusal) }
            }
        }
        return Feedback(kind: .done, message: readings.map(\.summary).joined(separator: ", then "))
    }

    /// Returns why the step did not apply, or `nil` if it worked.
    private func perform(_ step: VoiceStep) -> String? {
        switch step {
        case .refuse(let reason): return reason
        case .requireSelection: return editor.selection.isEmpty ? Refusals.nothingSelected : nil
        case .clipboard(let action):
            if runClipboardAction(action) { return nil }
            return action == .cut || action == .copy ? Refusals.nothingSelected : "There is nothing to paste."
        case .run(let command, let times):
            for time in 0..<times where !editor.perform(command) {
                return time == 0 ? Refusals.reason(for: command) : nil
            }
            return nil
        }
    }
}

extension Reading {
    /// Always worth asking about, however sure the model is.
    var deletesDocument: Bool { path == ["change", "delete"] && details.target?.unit == .document }
}

extension RichDocument {
    /// The character before a position, or `nil` at the start of a paragraph.
    fileprivate func text(before position: Int) -> Character? {
        let paragraph = paragraphs(touching: position..<position)[0]
        guard position > paragraph.start else { return nil }
        return content(in: paragraph.start..<position).text.last
    }
}
