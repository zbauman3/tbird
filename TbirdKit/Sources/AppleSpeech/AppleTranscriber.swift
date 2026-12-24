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
