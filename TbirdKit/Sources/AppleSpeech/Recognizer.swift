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
    private let progress: Progress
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
        let progress = Progress()
        self.progress = progress
        results = Task {
            do {
                try await Self.deliver(heard, to: phrases, in: style, settings, analyzer, progress)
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

    /// Whether another recognizer has to go on, with `heardSinceLastWord`. When a phrase is ended early,
    /// the recognizer also forgets about a second after it. So it can miss the start of the next word, or all
    /// of a short one. With text, that only happens to words that had started by then.
    var isDone: Bool { progress.state.withLock { $0.isDone } }

    /// Sound after the last word that was delivered, for up to 5 seconds.
    var heardSinceLastWord: [AVReadOnlyAudioPCMBuffer] {
        let end = progress.state.withLock { $0.lastWordEnd }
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

            var isAddedPunctuation: Bool { end - start < 0.05 && !text.contains { $0.isLetter || $0.isNumber || $0.isNewline } }
        }

        var text: String
        /// Otherwise, the text can still change.
        let isFinal: Bool
        /// In seconds since the recognizer started.
        let end: Double
        var words: [Word] = []

        /// Where the last word stops. Punctuation that nobody said takes no time, and can come much later.
        var lastWordEnd: Double { words.last { !$0.isAddedPunctuation }?.end ?? end }

        /// Takes away what someone started to say after these unfinished words, and tells whether there was
        /// anything. Words without a silence before them were only late, and stay.
        mutating func removeWords(after unfinished: Heard) -> Bool {
            let last = QuickPhrases.plain(unfinished.text).split(separator: " ").last.map { " " + $0 }
            let shown = last.flatMap { last in words.lastIndex { (" " + QuickPhrases.plain($0.text)).hasSuffix(last) } }
            var end = Double.infinity
            let first = words.indices.first { index in
                let word = words[index]
                guard !word.isAddedPunctuation else { return false }
                defer { end = word.end }
                return word.start - end >= 0.1 && shown.map { index > $0 } ?? (word.start >= unfinished.end)
            }
            guard let first else { return false }
            words.removeSubrange(first...)
            text = words.map(\.text).joined()
            return true
        }
    }

    private static func deliver(
        _ heard: AsyncThrowingStream<Heard, any Error>, to phrases: AsyncThrowingStream<SpokenWords, any Error>.Continuation,
        in style: AppleTranscriber.Style, _ settings: AppleTranscriber.Settings, _ analyzer: SpeechAnalyzer, _ progress: Progress
    ) async throws {
        let quickPhrases = QuickPhrases(settings.quickPhrases)
        var latest = "", ending: Task<Void, Never>?
        defer { ending?.cancel() }
        for try await var item in heard {
            // "New line" and "comma" arrive as the characters themselves.
            func clean(_ text: String) -> String {
                let text = text.trimmingCharacters(in: .whitespaces)
                return style == .commands ? withoutRepeatedWords(text) : text
            }
            if item.isFinal {
                ending?.cancel()
                let endedEarly = progress.state.withLock { state -> Heard? in
                    guard let unfinished = state.endsEarly, item.end >= unfinished.end else { return nil }
                    state.endsEarly = nil
                    return unfinished
                }
                // These are only half heard.
                let isCut = endedEarly.map { item.removeWords(after: $0) } ?? false
                // A period can follow by itself, long after the sentence. A spoken one is unfinished first.
                let isExtra = latest.isEmpty && !item.text.contains { $0.isLetter || $0.isNumber || $0.isNewline }
                latest = ""
                let found = isExtra ? [] : quickPhrases.split(item, atSilenceOf: style == .text ? settings.textGap : nil).map(clean).filter { !$0.isEmpty }
                guard !Task.isCancelled else { continue }
                if isExtra {
                    let ending = clean(item.text)
                    if !ending.isEmpty { phrases.yield(.ending(ending)) }
                } else if found.isEmpty {
                    phrases.yield(.unfinished(""))
                }
                for phrase in found { phrases.yield(.phrase(phrase)) }
                // Last, because another recognizer can take over right after this.
                progress.state.withLock { state in
                    state.lastWordEnd = item.lastWordEnd
                    if endedEarly != nil, style == .commands || isCut { state.isDone = true }
                }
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
                let unfinished = item
                ending = Task {
                    try? await Task.sleep(for: pause)
                    guard !Task.isCancelled else { return }
                    progress.state.withLock { $0.endsEarly = unfinished }
                    try? await analyzer.finalize(through: CMTime(seconds: unfinished.end, preferredTimescale: 16000))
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

private final class Progress: Sendable {
    struct State {
        /// In seconds since the recognizer started, like all times here.
        var lastWordEnd = 0.0
        /// The unfinished words that the recognizer was told to make a phrase of.
        var endsEarly: Recognizer.Heard?
        var isDone = false
    }

    let state = Mutex(State())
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
