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
        /// Phrases that ask for the other style, such as "command mode". Nobody has to pause after them:
        /// what follows is heard again by the recognizer for the new style. In text, they need a short
        /// silence before them, so "I like command mode" is text.
        public var handovers: [Style: [String]] = [:]
        /// Right after these, such as "the", a phrase in text only names the other style.
        public var wordsBeforeNames: [String] = []
        /// How long to wait before acting on one, in case its last word is still changing.
        public var handoverPause = Duration.milliseconds(100)

        public init() {}
    }

    public enum Problem: LocalizedError {
        case languageNotSupported

        public var errorDescription: String? { "This Mac cannot recognize speech in English." }
    }

    private let audio: any AudioSource
    private let settings: Settings
    private let choice: Mutex<(style: Style, isSpoken: Bool)>

    public init(audio: any AudioSource = Microphone(), style: Style = .text, settings: Settings = Settings()) {
        self.audio = audio
        self.settings = settings
        choice = Mutex((style, false))
    }

    public var style: Style { choice.withLock { $0.style } }

    /// Can be called at any time, also while transcribing. `isSpoken` tells whether the phrase that just
    /// arrived asked for it, as in "start commands", and then "undo". Then what was said after that phrase
    /// already belongs to the new style. Otherwise, everything so far belongs to the old one.
    public func change(to style: Style, isSpoken: Bool) { choice.withLock { $0 = (style, isSpoken) } }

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
        // Loading a recognizer takes a moment, so there is always a new one ready for each style. Otherwise
        // the first words would pile up, and separate commands would run together.
        @Sendable func prepare(_ style: Style) -> Task<Recognizer, any Error> {
            Task {
                try await Recognizer(style: style, settings: settings, phrases: phrases) { [self] in
                    // Another one takes over with the next bit of sound. Until then, text must not arrive as a command.
                    self.style == style
                }
            }
        }
        var ready = [Style.text: prepare(.text), .commands: prepare(.commands)]
        var recognizer: Recognizer?
        do {
            for recognizer in ready.values { _ = try await recognizer.value }
            for try await chunk in try await audio.record() {
                let (style, isSpoken) = choice.withLock { $0 }
                if recognizer?.style != style || recognizer?.isDone == true {
                    let old = recognizer, new = try await ready[style]!.value
                    recognizer = new
                    ready[style] = prepare(style)
                    if let old {
                        if old.style == style || isSpoken { for chunk in old.heardSinceLastWord { try new.hear(chunk) } }
                        await old.cancel()
                    }
                }
                try recognizer?.hear(chunk)
            }
            try Task.checkCancellation()
            try await recognizer?.finish()
        } catch {
            await recognizer?.cancel()
            await stop(ready)
            throw error
        }
        await stop(ready)
    }

    private func stop(_ recognizers: [Style: Task<Recognizer, any Error>]) async {
        for recognizer in recognizers.values { await (try? recognizer.value)?.cancel() }
    }
}
