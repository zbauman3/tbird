import AVFoundation
import Foundation
import Speech
import SpeechInput
import Synchronization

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
                let isExtra = latest.isEmpty && !item.text.contains { $0.isLetter || $0.isNumber || $0.isNewline }
                latest = ""
                lastPhraseEnd.seconds.withLock { $0 = item.end }
                let found = isExtra ? [] : quickPhrases.split(item, atSilenceOf: style == .text ? settings.textGap : nil).map(clean).filter { !$0.isEmpty }
                guard !Task.isCancelled else { continue }
                if isExtra {
                    let ending = clean(item.text)
                    if !ending.isEmpty { phrases.yield(.ending(ending)) }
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
    /// The words hold all of the text, in order: line breaks are words too, and what has no time of its own
    /// belongs to the word before it.
    init(_ text: AttributedString, isFinal: Bool, end: Double) {
        var words: [Word] = [], opening = ""
        for run in text.runs {
            let part = String(text[run.range].characters)
            if let time = run.audioTimeRange, part.contains(where: { !$0.isWhitespace || $0.isNewline }) {
                words.append(Word(text: opening + part, start: time.start.seconds, end: time.end.seconds))
                opening = ""
            } else if let last = words.last {
                words[words.count - 1] = Word(text: last.text + part, start: last.start, end: last.end)
            } else {
                opening += part
            }
        }
        self.init(text: String(text.characters), isFinal: isFinal, end: end, words: words)
    }
}
