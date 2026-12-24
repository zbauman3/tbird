import AVFoundation
import Foundation
import Speech
import SpeechInput
import Synchronization

/// Turns speech into phrases with the speech recognition of macOS. Nothing leaves the Mac.
public final class AppleTranscriber: Transcriber {
    /// What the user is saying. Each kind of speech has the recognizer that suits it best.
    public enum Style: Hashable, Sendable {
        /// Sentences, with punctuation. A phrase ends where the recognizer hears a sentence end.
        case text
        /// Short instructions. A phrase ends after a short pause.
        case commands
    }

    public struct Settings: Sendable {
        /// How long the words must stay the same before a command ends. Shorter is quicker, but
        /// cuts off people who stop to think.
        public var commandPause = Duration.milliseconds(700)
        /// Words and phrases to expect in commands. They make rare words such as "unbold" possible.
        public var commandHints: [String] = []

        public init() {}
    }

    public enum Problem: LocalizedError {
        case languageNotSupported

        public var errorDescription: String? { "This Mac cannot recognize speech in English." }
    }

    private let audio: any AudioSource
    private let settings: Settings
    private let currentStyle: Mutex<Style>

    public init(audio: any AudioSource = Microphone(), style: Style = .text, settings: Settings = Settings()) {
        self.audio = audio
        self.settings = settings
        currentStyle = Mutex(style)
    }

    /// Can change at any time, also while transcribing.
    public var style: Style {
        get { currentStyle.withLock { $0 } }
        set { currentStyle.withLock { $0 = newValue } }
    }

    public func transcribe() -> AsyncThrowingStream<SpokenWords, any Error> {
        AsyncThrowingStream { continuation in
            let work = Task {
                do {
                    try await self.run(continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    private func run(_ phrases: AsyncThrowingStream<SpokenWords, any Error>.Continuation) async throws {
        let settings = settings
        // Loading a recognizer takes a moment, so there is always one ready for each style. Otherwise
        // the first words would pile up, and separate commands would run together.
        @Sendable func prepare(_ style: Style) -> Task<Recognizer, any Error> {
            Task { try await Recognizer(style: style, settings: settings, phrases: phrases) }
        }
        var ready = [Style.text: prepare(.text), .commands: prepare(.commands)]
        var recognizer: Recognizer?
        do {
            for recognizer in ready.values { _ = try await recognizer.value }
            for try await chunk in try await audio.record() {
                let style = style
                if recognizer?.style != style {
                    let old = recognizer
                    recognizer = try await ready[style]!.value
                    if let old {
                        // A phrase arrives up to a second after it was said. What followed it belongs
                        // to the new style, as in "start commands", and then "undo".
                        for chunk in old.heardSinceLastPhrase { try recognizer?.hear(chunk) }
                        ready[old.style] = prepare(old.style)
                        await old.cancel()
                    }
                }
                try recognizer?.hear(chunk)
            }
            try Task.checkCancellation()
            try await recognizer?.finish()
        } catch {
            await stop(ready)
            throw error
        }
        await stop(ready)
    }

    private func stop(_ recognizers: [Style: Task<Recognizer, any Error>]) async {
        for recognizer in recognizers.values { await (try? recognizer.value)?.cancel() }
    }
}

/// One run of a recognizer for one style of speech. Only one task may use it at a time.
final class Recognizer: @unchecked Sendable {
    let style: AppleTranscriber.Style
    private let analyzer: SpeechAnalyzer
    private let converter: AnalyzerInputConverter
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let results: Task<Void, any Error>
    private let lastPhraseEnd: LastPhraseEnd
    private var recent: [(chunk: AVReadOnlyAudioPCMBuffer, start: Double)] = []
    private var time = 0.0

    init(style: AppleTranscriber.Style, settings: AppleTranscriber.Settings, phrases: AsyncThrowingStream<SpokenWords, any Error>.Continuation) async throws {
        self.style = style
        let module: any SpeechModule
        let heard: AsyncThrowingStream<Heard, any Error>
        switch style {
        case .text:
            guard let locale = await Self.locale(SpeechTranscriber.supportedLocale) else { throw AppleTranscriber.Problem.languageNotSupported }
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            module = transcriber
            heard = Self.stream(transcriber.results) { Heard(text: String($0.text.characters), isFinal: $0.isFinal, end: $0.range.end.seconds) }
        case .commands:
            guard let locale = await Self.locale(DictationTranscriber.supportedLocale) else { throw AppleTranscriber.Problem.languageNotSupported }
            let transcriber = DictationTranscriber(
                locale: locale, contentHints: [.shortForm], transcriptionOptions: [],
                reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
            module = transcriber
            heard = Self.stream(transcriber.results) { Heard(text: String($0.text.characters), isFinal: $0.isFinal, end: $0.range.end.seconds) }
        }
        // Does nothing if macOS already has the files for this language.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) { try await request.downloadAndInstall() }
        let context = AnalysisContext()
        if style == .commands { context.contextualStrings[.general] = settings.commandHints }
        converter = try await AnalyzerInputConverter.converter(compatibleWith: [module])
        // Keeping the models loaded makes switching between styles quick.
        let analyzer = SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        self.analyzer = analyzer
        try await analyzer.setContext(context)
        let (sequence, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.input = input
        let pause = style == .commands ? settings.commandPause : nil
        let lastPhraseEnd = LastPhraseEnd()
        self.lastPhraseEnd = lastPhraseEnd
        results = Task {
            do {
                try await Self.deliver(heard, to: phrases, in: style, endingAfter: pause, analyzer, lastPhraseEnd)
            } catch {
                if !Task.isCancelled { phrases.finish(throwing: error) }
                throw error
            }
        }
        try await analyzer.prepareToAnalyze(in: SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]))
        try await analyzer.start(inputSequence: sequence)
    }

    func hear(_ chunk: AVReadOnlyAudioPCMBuffer) throws {
        for part in try converter.convert(AVAudioPCMBuffer(copying: chunk), at: nil) { input.yield(part) }
        recent.append((chunk, time))
        time += Double(chunk.frameLength) / chunk.format.sampleRate
        recent.removeAll { $0.start < time - 5 }
    }

    /// Sound that is not part of a delivered phrase yet, for up to 5 seconds.
    var heardSinceLastPhrase: [AVReadOnlyAudioPCMBuffer] {
        let end = lastPhraseEnd.seconds.withLock { $0 }
        return recent.filter { $0.start >= end }.map(\.chunk)
    }

    /// Delivers everything heard so far.
    func finish() async throws {
        for part in try converter.flush() { input.yield(part) }
        input.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await results.value
    }

    /// Stops without delivering anything more.
    func cancel() async {
        results.cancel()
        input.finish()
        await analyzer.cancelAndFinishNow()
    }

    private struct Heard: Sendable {
        let text: String
        /// Otherwise, the text can still change.
        let isFinal: Bool
        /// In seconds since the recognizer started.
        let end: Double
    }

    private static func deliver(
        _ heard: AsyncThrowingStream<Heard, any Error>, to phrases: AsyncThrowingStream<SpokenWords, any Error>.Continuation,
        in style: AppleTranscriber.Style, endingAfter pause: Duration?, _ analyzer: SpeechAnalyzer, _ lastPhraseEnd: LastPhraseEnd
    ) async throws {
        var latest = "", ending: Task<Void, Never>?
        defer { ending?.cancel() }
        for try await item in heard {
            // For commands, "new line" and "comma" can arrive as the characters themselves.
            let text = item.text.trimmingCharacters(in: style == .commands ? .whitespaces : .whitespacesAndNewlines)
            let phrase = style == .commands ? withoutRepeatedWords(text) : text
            if item.isFinal {
                ending?.cancel()
                latest = ""
                lastPhraseEnd.seconds.withLock { $0 = item.end }
                // While writing, a period sometimes arrives by itself.
                let hasWords = style == .commands ? !phrase.isEmpty : phrase.contains { $0.isLetter || $0.isNumber }
                if !Task.isCancelled { phrases.yield(hasWords ? .phrase(phrase) : .unfinished("")) }
            } else if item.text != latest {
                latest = item.text
                if !Task.isCancelled { phrases.yield(.unfinished(phrase)) }
                guard let pause else { continue }
                ending?.cancel()
                ending = Task {
                    try? await Task.sleep(for: pause)
                    if !Task.isCancelled { try? await analyzer.finalize(through: nil) }
                }
            }
        }
    }

    /// "select select last word" becomes "select last word". The recognizer sometimes hears a word
    /// twice, and people sometimes say it twice. Commands hardly ever need that, but text can.
    static func withoutRepeatedWords(_ phrase: String) -> String {
        var words: [Substring] = []
        for word in phrase.split(separator: " ") where word.contains(where: \.isNumber) || words.last?.lowercased() != word.lowercased() { words.append(word) }
        return words.joined(separator: " ")
    }

    /// The user's kind of English. Commands only exist in English.
    private static func locale(_ supported: (Locale) async -> Locale?) async -> Locale? {
        if Locale.current.language.languageCode == .english, let own = await supported(.current) { return own }
        return await supported(Locale(identifier: "en_US"))
    }

    private static func stream<Results: AsyncSequence & Sendable>(
        _ results: Results, _ transform: @escaping @Sendable (Results.Element) -> Heard
    ) -> AsyncThrowingStream<Heard, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await result in results { continuation.yield(transform(result)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private final class LastPhraseEnd: Sendable {
    let seconds = Mutex(0.0)
}
