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
            /// The command was clear, but does not apply right now. Nothing changed, unless it was about undoing.
            case refused
            case notUnderstood
            /// Waits for yes or no.
            case question
            case info
        }

        public let kind: Kind
        public internal(set) var message: String
    }

    /// What came of a phrase.
    public enum Outcome: String, Hashable, Sendable {
        /// It became text in the document.
        case dictated
        case done, refused, notUnderstood
        /// tbird asked whether it understood a command right, and waits for the answer.
        case asked
        /// The answer was no.
        case declined
        /// Commands do not work, such as when the model cannot be loaded.
        case error
        /// Nothing to do, such as "help".
        case info

        /// Whether the user wanted something that did not happen.
        public var isProblem: Bool { [.refused, .notUnderstood, .declined, .error].contains(self) }
    }

    /// One phrase and what came of it.
    public struct LogEntry: Identifiable, Hashable, Sendable {
        public let id: Int
        public let mode: VoiceMode
        public let phrase: String
        /// What the phrase itself was read as.
        public internal(set) var readings: [Reading] = []
        public internal(set) var feedback: Feedback
        public internal(set) var outcome: Outcome
        /// The commands it was about. "Yes" and "again" are about earlier ones.
        public internal(set) var commands: [Reading] = []
        /// The phrase that tbird had asked about, if this one is the answer.
        public internal(set) var answers: String?
        /// Whether the microphone heard it.
        public internal(set) var isSpoken = false
        /// From the end of the phrase until everything was done.
        public internal(set) var duration: Duration = .zero
        /// The model that reads commands.
        public internal(set) var model = ""

        /// The phrase and its meaning, in the format of the test phrases.
        public var testLine: String {
            "\(phrase) => \(readings.isEmpty ? "none" : readings.map(\.code).joined(separator: " ; "))"
        }
    }

    /// What `report` is called with.
    public enum Event: Sendable {
        case startedListening(withMicrophone: Bool)
        case stoppedListening
        /// Listening stopped by itself.
        case failed(String)
        /// A phrase that was not dictation. Dictated text is never reported.
        case command(LogEntry)
    }

    private struct OpenQuestion {
        let phrase: String
        let readings: [Reading]
        /// Whether dictation mode was asked for too.
        let startsDictation: Bool
    }

    /// A place that phrases come from. It is called each time listening starts.
    public typealias Source = @MainActor () -> AsyncThrowingStream<SpokenWords, any Error>

    public var mode: VoiceMode = .dictation {
        didSet {
            guard mode != oldValue else { return }
            interrupt()
            if oldValue == .dictation { keepUnfinishedWords() }
            // The text was selected to change it, not to replace it.
            if mode == .dictation, let lastChange, lastChange.moment == editor.moment { goOn(after: lastChange) }
            startFollowingLooks()
            show(unfinished: SaidWords(text: ""))
            recognitionChanged(recognition, isRunningControl)
        }
    }
    /// Whether phrases are taken in, from anywhere.
    public private(set) var isListening = false
    public private(set) var isMicrophoneOn = false
    /// Voice still listens, but only for "resume listening". Everything else is dropped right away: it
    /// is not shown, kept, or logged.
    public private(set) var isPaused = false {
        didSet { if isPaused != oldValue { recognitionChanged(recognition, isRunningControl) } }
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
    public var unfinishedWords: String? { unfinished?.text }
    private var unfinished: SaidWords?

    @ObservationIgnored public var reader: CommandReader
    /// Provides the reader to use, if it can change or takes time to load. Called when listening
    /// starts and before each command, so it has to be quick once the reader is there.
    @ObservationIgnored public var prepareReader: (() async throws -> CommandReader)?
    /// Cut, copy, and paste belong to the text view. Returns `false` if it did nothing.
    @ObservationIgnored public var runClipboardAction: (ClipboardAction) -> Bool = { _ in false }
    /// Moves the cursor up or down by a line, as the arrow keys do. Returns whether it moved.
    @ObservationIgnored public var moveLine: (Direction) -> Bool = { _ in false }

    /// Shows words at the cursor that are not in the document yet, or takes them away if there are none. `replaced` is how many
    /// characters before the cursor they are going to replace, such as the space before a comma.
    @ObservationIgnored public var showUnfinishedText: (_ words: [Run], _ replaced: Int) -> Void = { _, _ in }
    /// Called when `recognition` may have changed, and with whether a phrase asked for it.
    @ObservationIgnored public var recognitionChanged: (_ recognition: VoiceMode, _ isSpoken: Bool) -> Void = { _, _ in }

    /// Called while someone speaks into the microphone, often, but not while voice is paused.
    @ObservationIgnored public var heardSpeech: () -> Void = {}

    /// Called with everything worth writing down, to find out later what went wrong.
    @ObservationIgnored public var report: (Event) -> Void = { _ in }

    @ObservationIgnored private let editor: EditorSession
    @ObservationIgnored private let source: Source
    @ObservationIgnored private let microphone: Source?
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// Commands that wait for the user to say yes.
    @ObservationIgnored private var pending: OpenQuestion?
    @ObservationIgnored private var lastReadings: [Reading] = []
    @ObservationIgnored private let writer: DictationWriter
    /// Unfinished words that were written when voice was paused. Their phrase can still arrive.
    @ObservationIgnored private var keptWords: [String] = []
    @ObservationIgnored private var isRunningControl = false
    /// How text at the cursor was going to look earlier, for words that arrive later than they were said.
    @ObservationIgnored private var looks = TypingLooks()
    /// The cursor, and the look of text typed there, as of the last event. Only while dictating.
    @ObservationIgnored private var typing: (cursor: Range<Int>, look: TextFormat)?
    @ObservationIgnored private var isWriting = false
    /// What commands changed last, such as making the selection bold.
    private struct Change {
        /// Any other moment means that something else happened since.
        var moment: EditorSession.Moment
        /// What was selected, and how its end looked before the first of these commands.
        var selection: Range<Int>
        var look: TextFormat
    }
    @ObservationIgnored private var lastChange: Change?
    /// Counts what ends a command that is still being understood: a pause, a new mode, or stopping.
    @ObservationIgnored private var interruptions = 0

    /// `source` is always there while listening. `microphone` joins it when the user turns it on.
    public init(editor: EditorSession, reader: CommandReader = CommandReader(), source: @escaping Source, microphone: Source? = nil) {
        self.editor = editor
        writer = DictationWriter(editor: editor)
        self.reader = reader
        self.source = source
        self.microphone = microphone
        editor.observe { [weak self] _ in self?.followLook() }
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
        startFollowingLooks()
        let phrases = Self.merged([(source(), false)] + (isMicrophoneOn ? [microphone?()].compactMap { $0 }.map { ($0, true) } : []))
        report(.startedListening(withMicrophone: isMicrophoneOn))
        if prepareReader != nil { Task { [weak self] in await self?.getReady() } }
        listening = Task { [weak self] in
            do {
                for try await (words, isSpoken) in phrases {
                    guard let self, !Task.isCancelled else { return }
                    if isSpoken, !self.isPaused { self.heardSpeech() }
                    switch words {
                    case .unfinished(let text, let starts): self.show(unfinished: self.withoutKeptWords(SaidWords(text: text, starts: starts)) ?? SaidWords(text: ""))
                    case .phrase(let text, let starts): await self.receive(text, starts: starts, isSpoken: isSpoken)
                    }
                }
                if !Task.isCancelled { self?.finishListening() }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.finishListening()
                self.feedback = Feedback(kind: .refused, message: error.localizedDescription)
                self.hasFailed = true
                self.report(.failed(error.localizedDescription))
            }
        }
    }

    public func dismissFailure() { hasFailed = false }

    /// Phrases from all streams, in the order they arrive, and whether they were spoken. It ends when any
    /// of them does.
    private static func merged(_ streams: [(AsyncThrowingStream<SpokenWords, any Error>, isSpoken: Bool)]) -> AsyncThrowingStream<(SpokenWords, isSpoken: Bool), any Error> {
        AsyncThrowingStream { continuation in
            let tasks = streams.map { stream, isSpoken in
                Task {
                    do {
                        for try await phrase in stream { continuation.yield((phrase, isSpoken)) }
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
        interrupt()
        if mode == .dictation {
            // The recognizer goes on, so it will still finish the phrase. It may have been paused before.
            keptWords += Words(unfinishedWords ?? "").texts
            keepUnfinishedWords()
        }
        show(unfinished: SaidWords(text: ""))
        lastPhrase = nil
        isPaused = true
        feedback = Feedback(kind: .info, message: "Say “resume listening” to go on.")
    }

    public func resume() {
        guard isPaused else { return }
        isPaused = false
        feedback = Feedback(kind: .info, message: "Listening again.")
    }

    /// Puts `unfinishedText` into the document, unless nothing may change anymore because it is closing.
    public func stopListening(isClosing: Bool = false) {
        listening?.cancel()
        if isClosing { show(unfinished: SaidWords(text: "")) }
        finishListening()
    }

    private func finishListening() {
        let wasListening = isListening
        listening = nil
        isListening = false
        isMicrophoneOn = false
        isPaused = false
        interrupt()
        if mode == .dictation { keepUnfinishedWords() }
        show(unfinished: SaidWords(text: ""))
        keptWords = []
        startFollowingLooks()
        if wasListening { report(.stoppedListening) }
    }

    /// Forgets a question that waits for an answer, and a command that is not understood yet.
    private func interrupt() {
        pending = nil
        interruptions += 1
    }

    // MARK: Phrases

    private func show(unfinished words: SaidWords) {
        guard !isPaused, unfinishedWords ?? "" != words.text else { return }
        unfinished = words.text.isEmpty ? nil : words
        showUnfinished()
    }

    private func showUnfinished() {
        let preview = unfinishedDictation.map(writer.preview)
        showUnfinishedText(preview?.runs ?? [], preview?.replaced ?? 0)
    }

    /// Words that are only on screen so far, and are going to be text.
    public var unfinishedText: String? {
        guard mode == .dictation, let words = unfinishedWords else { return nil }
        // "Start commands" is not going to be text.
        return VoiceControl.matching(words, in: mode, isAsking: false) == nil ? words : nil
    }

    private var unfinishedDictation: Dictation? { unfinishedText == nil ? nil : unfinished.map(dictation) }

    /// The document with `unfinishedText` in it, to save everything that was said. Changes nothing.
    public var documentOnScreen: RichDocument {
        unfinishedDictation.map(writer.document) ?? editor.document
    }

    /// Writes what is on screen but not final yet, so that it does not get lost when speech stops.
    private func keepUnfinishedWords() {
        guard let words = unfinished, VoiceControl.matching(words.text, in: .dictation, isAsking: false) == nil else { return }
        show(unfinished: SaidWords(text: ""))
        write(words)
    }

    private func dictation(_ words: SaidWords) -> Dictation {
        Dictation(words.text, marks: reader.marks, looks: looks.looks(of: words, now: editor.directFormat))
    }

    private func write(_ words: SaidWords) {
        isWriting = true
        writer.write(dictation(words))
        isWriting = false
        looks.forget(through: words)
        if typing != nil { typing = (editor.selection, editor.directFormat) }
    }

    private func startFollowingLooks() {
        looks.forget()
        typing = isListening && mode == .dictation ? (editor.selection, editor.directFormat) : nil
    }

    /// Notices when someone turns on bold, for example, in any way. As long as the cursor stays, words that were said
    /// before that keep the look from before. Anywhere else, they look like the text there.
    private func followLook() {
        guard !isWriting, let last = typing else { return }
        let now = (cursor: editor.selection, look: editor.directFormat)
        typing = now
        guard now.cursor == last.cursor, now.cursor.isEmpty else { return looks.forget() }
        guard now.look != last.look else { return }
        looks.add(before: last.look, wordsBefore: unfinished?.wordCount ?? 0)
        guard unfinishedText != nil else { return }
        // Every command takes the words away. The text view has to know about this one first.
        Task { [weak self] in self?.showUnfinished() }
    }

    /// What is new in words that may start with some that were kept, or `nil` if nothing is.
    private func withoutKeptWords(_ said: SaidWords) -> SaidWords? {
        guard !keptWords.isEmpty else { return said }
        let words = Words(said.text)
        guard words.texts.starts(with: keptWords) else { return said }
        return words.words.count > keptWords.count ? said.ending(with: words.text(from: keptWords.count)) : nil
    }

    /// Handles one finished phrase. Phrases have to come one after the other.
    func receive(_ phrase: String, starts: [WordStart] = [], isSpoken: Bool = false) async {
        show(unfinished: SaidWords(text: ""))
        // A phrase can be a line break, and nothing else.
        let words = withoutKeptWords(SaidWords(text: phrase, starts: starts).trimmed)
        keptWords = []
        guard let words, case let phrase = words.text, !phrase.isEmpty, !isPaused || VoiceControl.resumes(phrase) else { return }
        lastPhrase = phrase
        let start = ContinuousClock.now
        let spokenIn = mode, asked = pending
        var readings: [Reading] = [], commands: [Reading] = []
        let result: Feedback
        var outcome: Outcome?, answers: String?
        if let control = VoiceControl.matching(phrase, in: mode, isAsking: pending != nil) {
            switch control {
            case .yes, .no, .cancel:
                commands = asked?.readings ?? []
                answers = asked?.phrase
                if control != .yes, asked != nil { outcome = .declined }
            case .again: commands = lastReadings
            // They always work, and have something to say afterwards.
            case .startDictation, .startCommands, .pause, .resume: outcome = .done
            case .help, .undo, .redo: break
            }
            result = run(control, phrase: phrase, count: control.count(in: Words(phrase).texts))
        } else if mode == .dictation {
            write(words)
            outcome = .dictated
            result = Feedback(kind: .done, message: "Wrote “\(phrase.replacing("\n", with: "↵"))”")
        } else if let correction = VoiceControl.correction(for: phrase) {
            pending = nil
            outcome = .notUnderstood
            result = Feedback(kind: .refused, message: correction)
        } else {
            pending = nil
            let before = interruptions
            do {
                if let prepareReader { reader = try await prepareReader() }
                let beforeDictation = try await reader.readBeforeDictation(phrase)
                if let beforeDictation { readings = beforeDictation } else { readings = try await reader.read(phrase) }
                // Stopping has to stop everything, also what was said just before.
                guard before == interruptions else { return }
                commands = readings
                result = decide(on: readings, phrase: phrase, startsDictation: beforeDictation != nil)
            } catch {
                guard before == interruptions else { return }
                outcome = .error
                result = Feedback(kind: .info, message: "Commands are not working: \(error.localizedDescription)")
            }
        }
        feedback = result
        let entry = LogEntry(
            id: (log.last?.id ?? 0) + 1, mode: spokenIn, phrase: phrase, readings: readings, feedback: result, outcome: outcome ?? result.kind.outcome,
            commands: commands, answers: answers, isSpoken: isSpoken, duration: ContinuousClock.now - start, model: reader.model.name)
        log.append(entry)
        if log.count > 500 { log.removeFirst() }
        if entry.outcome != .dictated { report(.command(entry)) }
    }

    private func run(_ control: VoiceControl, phrase: String, count: Int) -> Feedback {
        isRunningControl = true
        defer { isRunningControl = false }
        let waiting = pending
        pending = nil
        switch control {
        case .yes:
            return perform(waiting?.readings ?? [], startsDictation: waiting?.startsDictation ?? false)
        case .no, .cancel:
            return Feedback(kind: .info, message: waiting == nil ? "Nothing to cancel." : "Canceled.")
        case .again:
            if lastReadings.isEmpty { return Feedback(kind: .refused, message: "There is nothing to repeat.") }
            return decide(on: lastReadings, phrase: phrase)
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

    // MARK: Commands

    private func decide(on readings: [Reading], phrase: String, startsDictation: Bool = false) -> Feedback {
        let isUnsure = readings.contains { $0.confidence < reader.tuning.askBelow }
        guard !readings.isEmpty, readings.allSatisfy(\.isUnderstood), !isUnsure || !readings.contains(where: \.isRefused) else {
            // Doing half of what was asked would be confusing, and so is asking about what cannot work.
            return Feedback(kind: .notUnderstood, message: "I didn’t understand that. Say “what can I say?” for ideas.")
        }
        // "Delete everything", or "select all and delete"
        let deletesDocument = readings.contains(where: \.deletesDocument) || zip(readings, readings.dropFirst()).contains { $0.selectsDocument && $1.deletesSelection }
        if isUnsure || deletesDocument {
            pending = OpenQuestion(phrase: phrase, readings: readings, startsDictation: startsDictation)
            return Feedback(kind: .question, message: readings.map(\.summary).joined(separator: ", then ") + "? Say yes or no.")
        }
        return perform(readings, startsDictation: startsDictation)
    }

    /// The mode changes even if the command did not apply. Otherwise, the text that follows would be taken
    /// for commands.
    private func perform(_ readings: [Reading], startsDictation: Bool) -> Feedback {
        var feedback = perform(readings)
        guard startsDictation else { return feedback }
        _ = run(.startDictation, phrase: "", count: 1)
        feedback.message += feedback.kind == .done ? ", then dictation" : " This is dictation mode now."
        return feedback
    }

    private func perform(_ readings: [Reading]) -> Feedback {
        lastReadings = readings
        let steps = readings.flatMap(\.steps)
        // Known before anything happens. The clipboard, undo, and redo could not be taken back.
        for case .refuse(let reason) in steps { return Feedback(kind: .refused, message: reason) }
        struct Refusal: Error { let reason: String }
        // More changes to the same text count as one.
        var change = lastChange?.moment == editor.moment ? lastChange : nil
        lastChange = nil
        func performAll() throws(Refusal) {
            for reading in readings {
                for step in reading.steps {
                    if reading.path.first == "change", change?.selection != editor.selection {
                        change = Change(moment: editor.moment, selection: editor.selection, look: editor.formatAtSelectionEnd)
                    }
                    if let reason = perform(step) { throw Refusal(reason: reason) }
                }
            }
        }
        // One phrase is one step to undo, unless it is about undoing itself.
        let isHistory = steps.contains { [.run(.undo), .run(.redo)].contains($0.once) }
        do {
            // Doing half of what was asked would be confusing, so what came before a refusal is taken back.
            if isHistory { try performAll() } else { try editor.performAsOneStep(performAll) }
        } catch {
            return Feedback(kind: .refused, message: (error as? Refusal)?.reason ?? error.localizedDescription)
        }
        if readings.last?.path.first == "change", var change {
            change.moment = editor.moment
            lastChange = change
        }
        return Feedback(kind: .done, message: readings.map(\.summary).joined(separator: ", then "))
    }

    /// Puts the cursor after text that was changed. New words look as that text did before, so that only
    /// the text itself is bold, for example.
    private func goOn(after change: Change) {
        guard !editor.selection.isEmpty else { return }
        let isSameText = editor.selection == change.selection
        let new = editor.formatAtSelectionEnd, paragraphs = editor.selectedParagraphs
        let isWhole = paragraphs.first.map { $0.start >= editor.selection.lowerBound } == true
            && paragraphs.last.map { $0.end <= editor.selection.upperBound } == true
        editor.perform(.collapseSelection(.forward))
        guard isSameText else { return }
        // What was taken away does not come back.
        var look = change.look.keeping(new)
        if isWhole {
            // A font for whole paragraphs is meant for the text that follows, too.
            look.fontName = new.fontName
            look.fontSize = new.fontSize
        }
        if look != new { editor.perform(.formatTyping(look)) }
    }

    /// Returns why the step did not apply, or `nil` if it worked.
    private func perform(_ step: VoiceStep) -> String? {
        switch step {
        case .refuse(let reason): return reason
        case .write(let text):
            // Unlike typing, adding something is not meant to replace what is selected. "Replace that with" is.
            editor.perform(.collapseSelection(.forward))
            writer.write(Dictation(text))
            return nil
        case .requireSelection: return editor.selection.isEmpty ? Refusals.nothingSelected : nil
        case .clipboard(let action):
            if runClipboardAction(action) { return nil }
            return switch action {
            case .cut, .copy, .copyPlain: Refusals.nothingSelected
            case .paste, .pastePlain: "There is nothing to paste."
            }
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

extension VoiceSession.Feedback.Kind {
    fileprivate var outcome: VoiceSession.Outcome {
        switch self {
        case .done: .done
        case .refused: .refused
        case .notUnderstood: .notUnderstood
        case .question: .asked
        case .info: .info
        }
    }
}

extension VoiceStep {
    /// The same step without a count.
    fileprivate var once: VoiceStep {
        if case .run(let command, _) = self { .run(command) } else { self }
    }
}

extension Reading {
    /// Always worth asking about, however sure the model is.
    var deletesDocument: Bool { path == ["change", "delete"] && details.target?.unit == .document }
    var selectsDocument: Bool { path == ["select", "unit"] && details.target?.unit == .document }
    var deletesSelection: Bool { path == ["change", "delete"] && details.target == nil }
}

extension TextFormat {
    /// This format without what `other` does not have at all.
    fileprivate func keeping(_ other: TextFormat) -> TextFormat {
        var result = self
        func keep(_ isOn: WritableKeyPath<TextFormat, Bool?>) {
            if other[keyPath: isOn] != true { result[keyPath: isOn] = other[keyPath: isOn] }
        }
        for isOn in [\TextFormat.bold, \.italic, \.underline, \.strikethrough, \.smallCaps] { keep(isOn) }
        if other.script == nil || other.script == .normal { result.script = other.script }
        if other.fontName == nil { result.fontName = nil }
        if other.fontSize == nil { result.fontSize = nil }
        if other.fontWeight == nil { result.fontWeight = nil }
        if other.color == nil { result.color = nil }
        if other.highlight == nil { result.highlight = nil }
        if other.letterSpacing == nil { result.letterSpacing = nil }
        return result
    }
}
