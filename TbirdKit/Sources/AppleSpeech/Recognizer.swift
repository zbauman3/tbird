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

    /// It stops delivering as soon as `isWanted` says so.
    init(
        style: AppleTranscriber.Style, settings: AppleTranscriber.Settings, phrases: AsyncThrowingStream<SpokenWords, any Error>.Continuation,
        isWanted: @escaping @Sendable () -> Bool
    ) async throws {
        self.style = style
        guard let locale = await Self.locale(DictationTranscriber.supportedLocale) else { throw AppleTranscriber.Problem.languageNotSupported }
        let transcriber = DictationTranscriber(
            // Without `.punctuation`, it only writes the marks that someone says.
            locale: locale, contentHints: style == .commands ? [.shortForm] : [], transcriptionOptions: [],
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
                try await Self.deliver(heard, in: style, settings, analyzer, progress) { if isWanted() { phrases.yield($0) } }
            } catch {
                if !Task.isCancelled { phrases.finish(throwing: error) }
                throw error
            }
        }
        try await analyzer.prepareToAnalyze(in: SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]))
        try await analyzer.start(inputSequence: sequence)
    }

    func hear(_ chunk: AVReadOnlyAudioPCMBuffer) throws {
        progress.state.withLock { $0.sound.add(chunk) }
        for part in try converter.convert(AVAudioPCMBuffer(copying: chunk), at: nil) { input.yield(part) }
    }

    /// Whether another recognizer has to go on, with `heardSinceLastWord`. When a phrase is ended early,
    /// the recognizer also forgets about a second after it. So it can miss the start of the next word, or all
    /// of a short one. With text, that only happens to words that had started by then.
    var isDone: Bool { progress.state.withLock { $0.isDone } }

    /// Sound after the last word that was delivered, for up to 5 seconds.
    var heardSinceLastWord: [AVReadOnlyAudioPCMBuffer] {
        progress.state.withLock { $0.sound.after($0.lastWordEnd) }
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
            /// The times that this text had on screen, and from which of its characters on. They count instead of `start` for
            /// how it looks. Empty if it was never on screen.
            var shownStarts: [(offset: Int, time: Double)] = []
        }

        var text: String
        /// Otherwise, the text can still change.
        let isFinal: Bool
        /// In seconds since the recognizer started.
        let end: Double
        var words: [Word] = []

        var lastWordEnd: Double { words.last?.end ?? end }

        func part(_ range: some RangeExpression<Int>) -> Heard {
            var part = self
            part.words = Array(words[range])
            part.text = part.words.map(\.text).joined()
            return part
        }

        /// When each word was said, for the text without white space around it. Line breaks stay. Words that were on screen
        /// keep the times that they had there.
        func starts(since beginning: SuspendingClock.Instant?) -> [WordStart] {
            guard let beginning else { return [] }
            func isSpace(_ character: Character) -> Bool { character.isWhitespace && !character.isNewline }
            var position = -text.prefix(while: isSpace).count, starts: [WordStart] = []
            for word in words {
                let space = word.text.prefix(while: isSpace).count
                if space < word.text.count {
                    for (offset, time) in word.shownStarts.isEmpty ? [(space, word.start)] : word.shownStarts {
                        starts.append(WordStart(position: position + offset, time: beginning + .seconds(time)))
                    }
                }
                position += word.text.count
            }
            return starts
        }

        /// Adds commas where someone stopped for a moment, so that "select last word, bold" is two commands.
        mutating func markSilences(in sound: RecentSound) {
            for index in words.indices.dropFirst() where words[index].start - words[index - 1].end > QuickPhrases.shortGap {
                let word = words[index - 1], text = word.text.trimmingCharacters(in: .whitespaces)
                guard text.last?.isLetter == true, !word.text.contains(where: \.isNewline),
                      sound.silence(in: word.start..<words[index].start + 0.1, atLeast: 0.18, whileSaying: word.start..<words[index].end) != nil else { continue }
                words[index - 1] = Word(text: text + ", ", start: word.start, end: word.end)
            }
            self.text = words.map(\.text).joined()
        }

        /// Adds a word that got lost at the end.
        func adding(_ word: String) -> Heard {
            var result = self
            let start = lastWordEnd
            result.words.append(Word(text: (result.words.last?.text.last?.isWhitespace == true ? "" : " ") + word, start: start, end: max(end, start + 0.1)))
            result.text = result.words.map(\.text).joined()
            return result
        }

        /// Takes away what someone started to say after these unfinished words, and tells whether there was
        /// anything. Words without a silence before them were only late, and stay.
        mutating func removeWords(after unfinished: Heard) -> Bool {
            let last = QuickPhrases.plain(unfinished.text).split(separator: " ").last.map { " " + $0 }
            let shown = last.flatMap { last in words.lastIndex { (" " + QuickPhrases.plain($0.text)).hasSuffix(last) } }
            var end = Double.infinity
            let first = words.indices.first { index in
                let word = words[index]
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
        _ heard: AsyncThrowingStream<Heard, any Error>, in style: AppleTranscriber.Style, _ settings: AppleTranscriber.Settings,
        _ analyzer: SpeechAnalyzer, _ progress: Progress, to receive: (SpokenWords) -> Void
    ) async throws {
        let quickPhrases = QuickPhrases(settings.quickPhrases)
        let handovers = QuickPhrases(settings.handovers[style] ?? [], notAfter: style == .text ? settings.wordsBeforeNames : [])
        // The same for a whole phrase. What is known about it gets better with time, but words must not move on screen.
        var beginning: SuspendingClock.Instant?
        var latest = "", arrivals = Arrivals(), ending: Task<Void, Never>?, handingOver: Task<Void, Never>?
        defer {
            ending?.cancel()
            handingOver?.cancel()
        }
        @Sendable func end(through unfinished: Heard) async {
            progress.state.withLock { $0.endsEarly = unfinished }
            try? await analyzer.finalize(through: CMTime(seconds: unfinished.end, preferredTimescale: 16000))
        }
        for try await var item in heard {
            // "New line" and "comma" arrive as the characters themselves.
            func clean(_ text: String) -> String {
                let text = text.trimmingCharacters(in: .whitespaces)
                return style == .commands ? withoutRepeatedWords(text) : text
            }
            beginning = beginning ?? progress.state.withLock { $0.sound.beginning }
            if item.isFinal {
                defer { beginning = nil }
                ending?.cancel()
                handingOver?.cancel()
                handingOver = nil
                let endedEarly = progress.state.withLock { state -> Heard? in
                    guard let unfinished = state.endsEarly, item.end >= unfinished.end else { return nil }
                    state.endsEarly = nil
                    return unfinished
                }
                if let endedEarly, let phrase = handovers.missing(from: item, heardIn: endedEarly) { item = item.adding(phrase) }
                var isCut = false
                var handover = handovers.first(in: item)
                var phraseEnd: Double?
                if let found = handover {
                    let sound = progress.state.withLock { $0.sound }
                    if !found.isApart { handover?.isApart = Self.isApart(found.words, of: item, in: sound) }
                    phraseEnd = Self.end(of: found.words, of: item, in: sound)
                }
                if let found = handover, found.isApart || endedEarly != nil {
                    // Another recognizer hears the rest again. "I like command mode" goes on as text.
                    item = item.part(..<found.words.upperBound)
                    isCut = true
                } else if let endedEarly {
                    // These are only half heard.
                    isCut = item.removeWords(after: endedEarly)
                }
                if handover?.isApart == false { handover = nil }
                latest = ""
                if style == .text { arrivals.keepTimes(in: &item) }
                arrivals = Arrivals()
                let silence = style == .text ? settings.textGap : nil
                var parts = if let handover {
                    quickPhrases.split(item.part(..<handover.words.lowerBound), atSilenceOf: silence) + [item.part(handover.words.lowerBound...)]
                } else {
                    quickPhrases.split(item, atSilenceOf: silence)
                }
                if style == .commands {
                    let sound = progress.state.withLock { $0.sound }
                    for index in parts.indices { parts[index].markSilences(in: sound) }
                }
                // Commands need no times, and lose words that were said twice.
                let found = parts.map { (text: clean($0.text), starts: style == .text ? $0.starts(since: beginning) : []) }.filter { !$0.text.isEmpty }
                guard !Task.isCancelled else { continue }
                if found.isEmpty { receive(.unfinished("")) }
                for phrase in found { receive(.phrase(phrase.text, starts: phrase.starts)) }
                // Last, because another recognizer can take over right after this.
                progress.state.withLock { state in
                    state.lastWordEnd = isCut ? phraseEnd ?? item.lastWordEnd : item.lastWordEnd
                    if isCut || endedEarly != nil && style == .commands { state.isDone = true }
                }
                // Whatever this one still says, the other one says too.
                if isCut { return }
            } else if item.text != latest {
                latest = item.text
                if !Task.isCancelled {
                    receive(.unfinished(clean(item.text), starts: style == .text ? arrivals.timed(item).starts(since: beginning) : []))
                }
                ending?.cancel()
                progress.state.withLock { $0.unfinished = item }
                if handovers.isIn(item.text) {
                    // More words do not stop this, because nobody has to pause.
                    handingOver = handingOver ?? Task {
                        try? await Task.sleep(for: settings.handoverPause)
                        guard !Task.isCancelled, let unfinished = progress.state.withLock({ $0.unfinished }) else { return }
                        await end(through: unfinished)
                    }
                    continue
                }
                handingOver?.cancel()
                handingOver = nil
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
                    // The recognizer can be late, so someone may still be in the middle of a word. Noise must
                    // not keep a command from ending.
                    for _ in 0..<8 where !Task.isCancelled && progress.state.withLock({ $0.sound }).isInTheMiddleOfAWord { try? await Task.sleep(for: .milliseconds(50)) }
                    guard !Task.isCancelled else { return }
                    await end(through: unfinished)
                }
            }
        }
    }

    /// Whether there was a short silence before some words. The one inside "like command" lasts up to 0.14 s.
    private static func isApart(_ words: Range<Int>, of heard: Heard, in sound: RecentSound) -> Bool {
        let start = heard.words[words.lowerBound].start, end = heard.words[words.upperBound - 1].end
        guard let silence = sound.silence(in: start - 0.25..<start + 0.45, atLeast: 0.18, whileSaying: start - 0.25..<end) else { return false }
        return silence.upperBound < start + 0.45
    }

    /// When a phrase was really over, or `nil` if there was no silence after it.
    private static func end(of words: Range<Int>, of heard: Heard, in sound: RecentSound) -> Double? {
        let start = heard.words[words.lowerBound].start
        let limit = heard.words[words.upperBound...].first.map { min($0.start + 0.1, heard.end) } ?? heard.end
        // Nobody says it faster than this. Before that, there can be a silence inside it. The last word says
        // more than the first one, which can be stretched over something that was not understood.
        func soonest(_ words: Range<Int>) -> Double { heard.words[words.lowerBound].start + 0.05 * Double(heard.part(words).text.count { $0.isLetter }) }
        let earliest = max(soonest(words), soonest(words.upperBound - 1..<words.upperBound))
        guard earliest < limit, let silence = sound.silence(in: earliest..<limit, atLeast: 0.05, whileSaying: start..<limit) else { return nil }
        // The next word needs a clean start.
        return max(silence.lowerBound, silence.upperBound - 0.1)
    }

    /// "select select last word" becomes "select last word". The recognizer sometimes hears a word
    /// twice, and people sometimes say it twice. Commands hardly ever need that, but text can.
    static func withoutRepeatedWords(_ phrase: String) -> String {
        var words: [Substring] = []
        for word in phrase.split(separator: " ") where word.contains(where: \.isNumber) || words.last.map({ QuickPhrases.plain(String($0)) }) != QuickPhrases.plain(String(word)) { words.append(word) }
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

/// Estimates when unfinished words were said. The recognizer only knows when the first of them began, until they are
/// final. The estimate is within about 0.1 s for most words. The final words then keep the estimates, even though their real
/// times are known: whether a word looks bold must not change once it is on screen.
struct Arrivals {
    /// A word shows up this long after its beginning, and later still the longer nothing else showed up before it: it is a long
    /// word then, or the first one after a pause. Measured with recordings of computer voices, against the times in the final text.
    private static func delay(after quiet: Double) -> Double { 0.45 + 0.45 * min(quiet, 0.5) }
    /// How far the recognizer had listened when it showed each word first.
    private var ends: [Double] = []
    /// The latest unfinished words, one for each of `ends`.
    private var words: [Recognizer.Heard.Word] = []

    /// Splits text into words that keep the white space before them.
    private static func split(_ text: String) -> [String] {
        var rest = Substring(text), words: [String] = []
        while !rest.isEmpty {
            let length = rest.prefix(while: \.isWhitespace).count + rest.drop(while: \.isWhitespace).prefix { !$0.isWhitespace }.count
            words.append(String(rest.prefix(length)))
            rest = rest.dropFirst(length)
        }
        return words
    }

    /// The same text, with a time for each word.
    mutating func timed(_ heard: Recognizer.Heard) -> Recognizer.Heard {
        words = []
        for part in heard.words {
            for word in Self.split(part.text) {
                if words.count == ends.count { ends.append(heard.end) }
                let shown = ends[words.count], previous = words.isEmpty ? part.start : ends[words.count - 1]
                let start = max(words.last?.start ?? part.start, shown - Self.delay(after: shown - previous))
                words.append(.init(text: word, start: start, end: part.end))
            }
        }
        // Words that went away can come back as others.
        ends.removeSubrange(words.count...)
        var result = heard
        result.words = words
        return result
    }

    /// Gives final words the times that they had on screen. Words can still have changed, so the ones between two that
    /// stayed the same are matched in order.
    func keepTimes(in heard: inout Recognizer.Heard) {
        guard !words.isEmpty else { return }
        // Said punctuation can be a word of its own now, but was part of the one before it on screen.
        let after = Self.split(heard.words.map(\.text).joined())
        func plain(_ text: String) -> String { text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation } }
        let changes = after.map(plain).difference(from: words.map { plain($0.text) })
        var removed: Set<Int> = [], added: Set<Int> = []
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        let same = zip(words.indices.filter { !removed.contains($0) }, after.indices.filter { !added.contains($0) })

        // Without a match, a word was not on screen, and has its real time.
        var times = [Double?](repeating: nil, count: after.count), old = 0, new = 0
        for (nextOld, nextNew) in Array(same) + [(words.count, after.count)] {
            for index in new..<nextNew where old < nextOld { times[index] = words[min(old + index - new, nextOld - 1)].start }
            if nextNew < after.count { times[nextNew] = words[nextOld].start }
            (old, new) = (nextOld + 1, nextNew + 1)
        }

        var beginnings: [(position: Int, time: Double?)] = [], length = 0
        for (word, time) in zip(after, times) {
            beginnings.append((length + word.prefix { $0.isWhitespace && !$0.isNewline }.count, time))
            length += word.count
        }
        var position = 0
        for index in heard.words.indices {
            let word = heard.words[index], range = position..<position + word.text.count
            var starts = beginnings.filter { range.contains($0.position) }.map { ($0.position - position, $0.time ?? word.start) }
            // The rest of a word that began before looks like its beginning.
            if starts.isEmpty, let time = beginnings.last(where: { $0.position < range.lowerBound })?.time { starts = [(0, time)] }
            heard.words[index].shownStarts = starts
            position = range.upperBound
        }
    }
}

private final class Progress: Sendable {
    struct State {
        /// In seconds since the recognizer started, like all times here.
        var lastWordEnd = 0.0
        var sound = RecentSound()
        /// The unfinished words that the recognizer was told to make a phrase of.
        var endsEarly: Recognizer.Heard?
        /// The latest unfinished words.
        var unfinished: Recognizer.Heard?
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
