import AVFoundation
import Foundation
import Speech
import SpeechInput
import Synchronization

/// Turns speech into phrases with the speech recognition of macOS. Nothing leaves the Mac.
public final class AppleTranscriber: Transcriber {
    /// What the user is saying. Each kind of speech has a recognizer that is set up for it.
    public enum Style: Hashable, Sendable {
        /// Sentences, with punctuation. A phrase ends after a pause.
        case text
        /// Short instructions. A phrase ends after a short pause.
        case commands
    }

    public struct Settings: Sendable {
        /// How long the words must stay the same before a command ends. Shorter is quicker, but
        /// cuts off people who stop to think.
        public var commandPause = Duration.milliseconds(700)
        /// Silence that makes two phrases of dictated text, in seconds. It only says where to cut: the
        /// recognizer decides when text is final, after about 2 seconds. Hurrying it loses words.
        public var textGap = 0.7
        /// Words and phrases to expect in commands. They make rare words such as "unbold" possible.
        public var commandHints: [String] = []
        /// The same for text. They also make other words less likely, so there should be few.
        public var textHints: [String] = []
        /// Phrases that are complete once they are said, such as "start commands". They end sooner,
        /// and become a phrase of their own if there is a short pause before them.
        public var quickPhrases: [String] = []
        public var quickPause = Duration.milliseconds(400)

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
                        // to the new style, as in "start commands", and then "undo". If the switch did
                        // not come from a phrase, everything so far belongs to the old style.
                        if old.hasJustDeliveredPhrase { for chunk in old.heardSinceLastPhrase { try recognizer?.hear(chunk) } }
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
        guard let locale = await Self.locale(DictationTranscriber.supportedLocale) else { throw AppleTranscriber.Problem.languageNotSupported }
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: style == .commands ? [.shortForm] : [], transcriptionOptions: style == .commands ? [] : [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [.audioTimeRange])
        let heard = Self.stream(transcriber.results) { Heard($0.text, isFinal: $0.isFinal, end: $0.range.end.seconds) }
        // Does nothing if macOS already has the files for this language.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
        let context = AnalysisContext()
        context.contextualStrings[.general] = style == .commands ? settings.commandHints : settings.textHints
        converter = try await AnalyzerInputConverter.converter(compatibleWith: [transcriber])
        // Keeping the models loaded makes switching between styles quick.
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        self.analyzer = analyzer
        try await analyzer.setContext(context)
        let (sequence, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.input = input
        let lastPhraseEnd = LastPhraseEnd()
        self.lastPhraseEnd = lastPhraseEnd
        results = Task {
            do {
                try await Self.deliver(heard, to: phrases, in: style, settings, analyzer, lastPhraseEnd)
            } catch {
                if !Task.isCancelled { phrases.finish(throwing: error) }
                throw error
            }
        }
        try await analyzer.prepareToAnalyze(in: SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]))
        try await analyzer.start(inputSequence: sequence)
    }

    func hear(_ chunk: AVReadOnlyAudioPCMBuffer) throws {
        for part in try converter.convert(AVAudioPCMBuffer(copying: chunk), at: nil) { input.yield(part) }
        recent.append((chunk, time))
        time += Double(chunk.frameLength) / chunk.format.sampleRate
        recent.removeAll { $0.start < time - 5 }
    }

    var hasJustDeliveredPhrase: Bool { lastPhraseEnd.delivery.withLock { $0.map { ContinuousClock.now - $0 < .seconds(1) } ?? false } }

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

    struct Heard: Sendable {
        struct Word: Sendable {
            let text: String
            let start: Double
            let end: Double
        }

        let text: String
        /// Otherwise, the text can still change.
        let isFinal: Bool
        /// In seconds since the recognizer started.
        let end: Double
        var words: [Word] = []
    }

    private static func deliver(
        _ heard: AsyncThrowingStream<Heard, any Error>, to phrases: AsyncThrowingStream<SpokenWords, any Error>.Continuation,
        in style: AppleTranscriber.Style, _ settings: AppleTranscriber.Settings, _ analyzer: SpeechAnalyzer, _ lastPhraseEnd: LastPhraseEnd
    ) async throws {
        let quickPhrases = QuickPhrases(settings.quickPhrases)
        var latest = "", ending: Task<Void, Never>?
        defer { ending?.cancel() }
        for try await item in heard {
            // "New line" and "comma" arrive as the characters themselves.
            func clean(_ text: String) -> String {
                let text = text.trimmingCharacters(in: .whitespaces)
                return style == .commands ? withoutRepeatedWords(text) : text
            }
            if item.isFinal {
                ending?.cancel()
                // A period can follow by itself, long after the sentence. A spoken one is unfinished first.
                let isExtra = latest.isEmpty && !item.text.contains { $0.isLetter || $0.isNumber }
                latest = ""
                lastPhraseEnd.seconds.withLock { $0 = item.end }
                let found = isExtra ? [] : quickPhrases.split(item, atSilenceOf: style == .text ? settings.textGap : nil).map(clean).filter { !$0.isEmpty }
                guard !Task.isCancelled else { continue }
                if isExtra {
                    phrases.yield(.ending(clean(item.text)))
                } else if found.isEmpty {
                    phrases.yield(.unfinished(""))
                }
                if !found.isEmpty { lastPhraseEnd.delivery.withLock { $0 = .now } }
                for phrase in found { phrases.yield(.phrase(phrase)) }
            } else if item.text != latest {
                latest = item.text
                if !Task.isCancelled { phrases.yield(.unfinished(clean(item.text))) }
                ending?.cancel()
                let normal = style == .commands ? settings.commandPause : nil
                let quick: Duration? = switch quickPhrases.ending(of: item.text) {
                case .complete: settings.quickPause
                case .canGoOn: settings.quickPause * 1.5
                case nil: nil
                }
                guard let pause = [normal, quick].compactMap({ $0 }).min() else { continue }
                // Not through what was heard since, because that can be the start of the next word.
                let end = CMTime(seconds: item.end, preferredTimescale: 16000)
                ending = Task {
                    try? await Task.sleep(for: pause)
                    if !Task.isCancelled { try? await analyzer.finalize(through: end) }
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
    let delivery = Mutex<ContinuousClock.Instant?>(nil)
}

extension Recognizer.Heard {
    init(_ text: AttributedString, isFinal: Bool, end: Double) {
        self.init(text: String(text.characters), isFinal: isFinal, end: end, words: text.runs.compactMap { run in
            let word = String(text[run.range].characters)
            guard let time = run.audioTimeRange, word.contains(where: { !$0.isWhitespace }) else { return nil }
            return Word(text: word, start: time.start.seconds, end: time.end.seconds)
        })
    }
}

/// Finds phrases that are complete once they are said.
struct QuickPhrases {
    enum Match { case complete, canGoOn }

    /// Silence that is long enough to set a quick phrase apart from the words beside it, in seconds.
    static let gap = 0.3

    private let phrases: Set<String>

    init(_ phrases: [String]) { self.phrases = Set(phrases.map(Self.plain)) }

    /// Whether the last words are a quick phrase. Some can go on: "undo" could become "undo that".
    func ending(of text: String) -> Match? {
        let text = " " + Self.plain(text)
        guard let phrase = phrases.filter({ text.hasSuffix(" " + $0) }).max(by: { $0.count < $1.count }) else { return nil }
        return phrases.contains { $0.hasPrefix(phrase + " ") } ? .canGoOn : .complete
    }

    /// Makes separate phrases of the quick ones that have silence around them. Other words are only
    /// cut at a silence of a given length.
    func split(_ heard: Recognizer.Heard, atSilenceOf length: Double? = nil) -> [String] {
        var parts: [(text: String, end: Double, silence: Double)] = []
        for word in heard.words {
            // Punctuation that nobody said takes no time.
            let isPunctuation = word.end - word.start < 0.05 && !word.text.contains { $0.isLetter || $0.isNumber || $0.isNewline }
            if let last = parts.last, isPunctuation || word.start - last.end < Self.gap {
                parts[parts.count - 1] = (last.text + word.text, isPunctuation ? last.end : word.end, last.silence)
            } else {
                parts.append((word.text, word.end, parts.last.map { word.start - $0.end } ?? 0))
            }
        }
        var result: [(text: String, isQuick: Bool)] = []
        for part in parts {
            let isQuick = phrases.contains(Self.plain(part.text))
            if let last = result.last, !isQuick, !last.isQuick, part.silence < length ?? .infinity {
                result[result.count - 1].text += part.text
            } else {
                result.append((part.text, isQuick))
            }
        }
        guard result.count > 1 else { return [heard.text] }
        // The recognizer writes a comma for the pause before a quick phrase.
        return result.indices.map { index in
            let text = result[index].text.trimmingCharacters(in: .whitespaces)
            return index + 1 < result.count && result[index + 1].isQuick && text.hasSuffix(",") && text.count > 1 ? String(text.dropLast()) : text
        }
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ")
    }
}
