import Decisions
import EditorCore
import Foundation
import Observation
import SpeechInput
import SpokenText

/// Voice for one document: it takes in phrases, and dictates or runs commands.
///
/// This is the only way in for speech. The microphone and the developer tool for typing phrases both
/// deliver phrases through a `Source`, so they behave exactly alike.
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

    /// A place that phrases come from. It is called each time listening starts.
    public typealias Source = @MainActor () -> AsyncThrowingStream<SpokenWords, any Error>

    public var mode: VoiceMode = .dictation {
        didSet {
            guard mode != oldValue else { return }
            pending = nil
            if oldValue == .dictation { keepUnfinishedWords() }
            lastWritten = nil
            show(unfinished: "")
            recognitionChanged(recognition)
        }
    }
    /// Whether phrases are taken in, from anywhere.
    public private(set) var isListening = false
    public private(set) var isMicrophoneOn = false
    /// Voice still listens, but only for "resume listening". Everything else is dropped right away: it
    /// is not shown, kept, or logged.
    public private(set) var isPaused = false {
        didSet { if isPaused != oldValue { recognitionChanged(recognition) } }
    }
    /// The mode whose way of recognizing speech fits best. While paused, that is always dictation: the one
    /// for commands ends phrases early, and "resume listening" lost its start after other talk.
    public var recognition: VoiceMode { isPaused ? .dictation : mode }
    /// Listening stopped by itself, and `feedback` says why.
    public private(set) var hasFailed = false
    public private(set) var feedback: Feedback?
    public private(set) var log: [LogEntry] = []
    /// The last thing heard.
    public private(set) var lastPhrase: String?
    /// What is being said right now. It can still change.
    public private(set) var unfinishedWords: String?

    @ObservationIgnored public var reader: CommandReader
    /// Provides the reader to use, if it can change or takes time to load. Called when listening
    /// starts and before each command, so it has to be quick once the reader is there.
    @ObservationIgnored public var prepareReader: (() async throws -> CommandReader)?
    /// Cut, copy, and paste belong to the text view. Returns `false` if it did nothing.
    @ObservationIgnored public var runClipboardAction: (ClipboardAction) -> Bool = { _ in false }
    /// Moves the cursor up or down by a line, as the arrow keys do. Returns whether it moved.
    @ObservationIgnored public var moveLine: (Direction) -> Bool = { _ in false }

    /// Shows words at the cursor that are not in the document yet, or takes them away with `nil`.
    @ObservationIgnored public var showUnfinishedText: (String?) -> Void = { _ in }
    /// Called when `recognition` may have changed, also by voice.
    @ObservationIgnored public var recognitionChanged: (VoiceMode) -> Void = { _ in }

    @ObservationIgnored private let editor: EditorSession
    @ObservationIgnored private let source: Source
    @ObservationIgnored private let microphone: Source?
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// Commands that wait for the user to say yes.
    @ObservationIgnored private var pending: [Reading]?
    @ObservationIgnored private var lastReadings: [Reading] = []
    @ObservationIgnored private var lastWritten: LastWritten?

    /// `source` is always there while listening. `microphone` joins it when the user turns it on.
    public init(editor: EditorSession, reader: CommandReader = CommandReader(), source: @escaping Source, microphone: Source? = nil) {
        self.editor = editor
        self.reader = reader
        self.source = source
        self.microphone = microphone
    }

    // MARK: Listening

    /// Does nothing if it is listening already, except that the microphone can still join.
    public func startListening(withMicrophone: Bool = false) {
        guard !isListening || withMicrophone && !isMicrophoneOn else { return }
        if isListening { stopListening() }
        isListening = true
        isMicrophoneOn = withMicrophone && microphone != nil
        isPaused = false
        hasFailed = false
        feedback = nil
        let phrases = Self.merged([source()] + (isMicrophoneOn ? [microphone?()].compactMap { $0 } : []))
        if prepareReader != nil { Task { [weak self] in await self?.getReady() } }
        listening = Task { [weak self] in
            do {
                for try await words in phrases {
                    guard let self, !Task.isCancelled else { return }
                    switch words {
                    case .unfinished(let words): self.show(unfinished: words)
                    case .phrase(let phrase): await self.receive(phrase)
                    case .ending(let punctuation): self.receive(ending: punctuation)
                    }
                }
                if !Task.isCancelled { self?.finishListening() }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.finishListening()
                self.feedback = Feedback(kind: .refused, message: error.localizedDescription)
                self.hasFailed = true
            }
        }
    }

    public func dismissFailure() { hasFailed = false }

    /// Phrases from all streams, in the order they arrive. It ends when any of them does.
    private static func merged(_ streams: [AsyncThrowingStream<SpokenWords, any Error>]) -> AsyncThrowingStream<SpokenWords, any Error> {
        AsyncThrowingStream { continuation in
            let tasks = streams.map { stream in
                Task {
                    do {
                        for try await phrase in stream { continuation.yield(phrase) }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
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

    public func pause() {
        guard isListening, !isPaused else { return }
        pending = nil
        if mode == .dictation { keepUnfinishedWords() }
        show(unfinished: "")
        lastWritten = nil
        lastPhrase = nil
        isPaused = true
        feedback = Feedback(kind: .info, message: "Say “resume listening” to go on.")
    }

    public func resume() {
        guard isPaused else { return }
        isPaused = false
        feedback = Feedback(kind: .info, message: "Listening again.")
    }

    public func stopListening() {
        listening?.cancel()
        finishListening()
    }

    private func finishListening() {
        listening = nil
        isListening = false
        isMicrophoneOn = false
        isPaused = false
        pending = nil
        if mode == .dictation { keepUnfinishedWords() }
        show(unfinished: "")
    }

    // MARK: Phrases

    private func show(unfinished words: String) {
        guard !isPaused, unfinishedWords ?? "" != words else { return }
        unfinishedWords = words.isEmpty ? nil : words
        // "Start commands" is not going to be text.
        let isText = !words.isEmpty && mode == .dictation && VoiceControl.matching(words, in: mode, isAsking: false) == nil
        showUnfinishedText(isText ? place(reader.marks.text(from: words)).text : nil)
    }

    /// Writes what is on screen but not final yet, so that it does not get lost when speech stops.
    private func keepUnfinishedWords() {
        guard let words = unfinishedWords, VoiceControl.matching(words, in: .dictation, isAsking: false) == nil else { return }
        show(unfinished: "")
        write(reader.marks.text(from: words))
    }

    /// Handles one finished phrase. Phrases have to come one after the other.
    func receive(_ phrase: String) async {
        // A phrase can be a line break, and nothing else.
        let phrase = phrase.trimmingCharacters(in: .whitespaces)
        show(unfinished: "")
        guard !phrase.isEmpty, !isPaused || VoiceControl.resumes(phrase) else { return }
        lastPhrase = phrase
        let spokenIn = mode
        var readings: [Reading] = []
        let result: Feedback
        if let control = VoiceControl.matching(phrase, in: mode, isAsking: pending != nil) {
            lastWritten = nil
            result = run(control, count: control.count(in: Words(phrase).texts))
        } else if mode == .dictation {
            write(reader.marks.text(from: phrase))
            result = Feedback(kind: .done, message: "Wrote “\(phrase.replacing("\n", with: "↵"))”")
        } else if let correction = VoiceControl.correction(for: phrase) {
            pending = nil
            result = Feedback(kind: .refused, message: correction)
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

    private func run(_ control: VoiceControl, count: Int) -> Feedback {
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
            return Feedback(kind: .info, message: "Try “go to the end”, “select last word”, “bold”, “delete that”, or “scratch that” to undo. Say “dictation mode” to write.")
        case .startDictation:
            mode = .dictation
            return Feedback(kind: .info, message: "Dictation. Say “scratch that” to undo, or “command mode” to edit.")
        case .startCommands:
            mode = .command
            return Feedback(kind: .info, message: "Commands. Say “dictation mode” to write.")
        case .undo, .redo:
            let command = control == .undo ? EditorCommand.undo : .redo
            var done = 0
            while done < count, editor.perform(command) { done += 1 }
            if done == 0 { return Feedback(kind: .refused, message: Refusals.reason(for: command)) }
            return Feedback(kind: .done, message: control == .undo ? "Undone. Say “redo that” to bring it back." : "Redone")
        case .pause:
            pause()
            return feedback ?? Feedback(kind: .info, message: "Paused.")
        case .resume:
            guard isPaused else { return Feedback(kind: .info, message: "Already listening.") }
            resume()
            return feedback ?? Feedback(kind: .info, message: "Listening again.")
        }
    }

    // MARK: Writing

    /// What was written last. The next phrase can depend on it, because recognizers see speech as one
    /// text: punctuation for this phrase can come at the start of the next one, or by itself.
    private struct LastWritten {
        let text: SpokenText
        let document: RichDocument
        let cursor: Range<Int>
        /// How the text before it ended.
        let context: Context
    }

    private enum Context {
        /// Something else happened, so the start of the phrase does not belong to the text before it.
        case separate
        /// The phrase goes on from the one before it.
        case continued(endsAutomatically: Bool)
    }

    private var context: Context {
        guard let lastWritten, lastWritten.cursor == editor.selection, lastWritten.document == editor.document else { return .separate }
        // Punctuation at the end of words may come from the recognizer, but a mark by itself was said.
        guard case .words(let words) = lastWritten.text.parts.last else { return .continued(endsAutomatically: false) }
        return .continued(endsAutomatically: words.last.map(SpokenText.automatic.contains) ?? false)
    }

    /// The text as it fits at the cursor, and how many characters before the cursor it replaces.
    private func place(_ text: SpokenText, in context: Context? = nil) -> (text: String, replaced: Int) {
        let cursor = editor.selection, document = editor.document
        var parts = text.parts, start = cursor.lowerBound
        if case .mark(let mark) = parts.first, let symbol = mark.text.first, SpokenText.automatic.contains(symbol) || mark.automaticBefore == .replaced, cursor.isEmpty {
            let previous = document.character(before: start), isLeading = parts.count > 1 && SpokenText.automatic.contains(symbol)
            switch context ?? self.context {
            case .separate:
                if isLeading { parts.removeFirst() }
            case .continued(let endsAutomatically):
                guard let previous, SpokenText.automatic.contains(previous) else { break }
                // One of the two has to go. What was said, or came later, is the better one.
                if endsAutomatically { start -= 1 } else if isLeading { parts.removeFirst() }
            }
        }
        var written = SpokenText(parts).written(after: document.character(before: start), startsSentence: document.startsSentence(at: start))
        if written.removesSpaceBefore, cursor.isEmpty, document.character(before: start) == " " {
            start -= 1
            written = SpokenText(parts).written(after: document.character(before: start), startsSentence: document.startsSentence(at: start))
        }
        let spaces = document.spaces(for: written.text, replacing: start..<cursor.upperBound)
        return (
            (written.touchesBefore ? "" : spaces.before) + written.text + (written.touchesAfter ? "" : spaces.after),
            cursor.lowerBound - start
        )
    }

    /// Writes at the cursor, in both modes. Each phrase is its own step when undoing.
    private func write(_ text: SpokenText, in given: Context? = nil) {
        let context = given ?? context
        let (string, replaced) = place(text, in: context)
        editor.endTyping()
        guard !string.isEmpty else { return }
        editor.performAsOneStep(named: "Dictation") {
            for _ in 0..<replaced { editor.perform(.delete(.backward, .character)) }
            for (index, line) in string.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                // The same as the Return key, so a list goes on.
                if index > 0 { editor.perform(.insertParagraph) }
                if !line.isEmpty { editor.perform(.insertText(String(line))) }
            }
        }
        editor.endTyping()
        lastWritten = LastWritten(text: text, document: editor.document, cursor: editor.selection, context: context)
    }

    /// Adds punctuation to the end of the last phrase, as if it had been there from the start.
    private func receive(ending punctuation: String) {
        guard let last = lastWritten, mode == .dictation, case .continued(false) = context, case .words(let words) = last.text.parts.last else { return }
        // Undoing has to take back both at once.
        editor.perform(.undo)
        write(SpokenText(last.text.parts.dropLast() + [.words(words + punctuation.trimmingCharacters(in: .whitespacesAndNewlines))]), in: last.context)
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
        case .write(let text):
            write(text)
            return nil
        case .requireSelection: return editor.selection.isEmpty ? Refusals.nothingSelected : nil
        case .clipboard(let action):
            if runClipboardAction(action) { return nil }
            return action == .cut || action == .copy ? Refusals.nothingSelected : "There is nothing to paste."
        case .moveLine(let direction, let times):
            for time in 0..<min(max(times, 1), 1000) where !moveLine(direction) {
                return time == 0 ? (direction == .backward ? "This is the first line." : "This is the last line.") : nil
            }
            return nil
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
