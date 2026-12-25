import AVFoundation
import Speech
import SpeechInput
import Testing
import VoiceCommands
@testable import AppleSpeech

/// Plays a recording at the speed of real speech, because pauses matter.
private struct Recording: AudioSource {
    let file: URL

    func record() async throws -> AsyncThrowingStream<AVReadOnlyAudioPCMBuffer, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let audio = try AVAudioFile(forReading: file), start = ContinuousClock.now
                var time = 0.0
                while audio.framePosition < audio.length, !Task.isCancelled {
                    let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.processingFormat.sampleRate / 10))!
                    try audio.read(into: buffer)
                    continuation.yield(AVReadOnlyAudioPCMBuffer(copying: buffer))
                    time += 0.1
                    try await Task.sleep(until: start + .seconds(time), clock: .continuous)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Has the system voice say something.
    static func saying(_ text: String) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".aiff")
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-o", file.path, text]
        try say.run()
        say.waitUntilExit()
        return file
    }
}

/// Without its language files, macOS would have to download them first.
private func canRecognizeSpeech() async -> Bool {
    let installed = await (SpeechTranscriber.installedLocales, DictationTranscriber.installedLocales)
    return [installed.0, installed.1].allSatisfy { $0.contains { $0.identifier(.bcp47) == "en-US" } }
}

private var settings: AppleTranscriber.Settings {
    var settings = AppleTranscriber.Settings()
    settings.commandHints = VoiceHints.commands
    settings.textHints = VoiceHints.dictation
    settings.quickPhrases = VoiceControl.quickPhrases
    return settings
}

private func plain(_ phrase: String) -> String { phrase.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " } }

@Test func repeatedWordsAreMerged() {
    #expect(Recognizer.withoutRepeatedWords("Select select last word") == "Select last word")
    #expect(Recognizer.withoutRepeatedWords("replace 2 2 with that") == "replace 2 2 with that")
}

@Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
func commandsArriveOneByOne() async throws {
    let file = try Recording.saying("go to the end [[slnc 1500]] unbold [[slnc 4000]] italicize the previous sentence [[slnc 1500]] undo [[slnc 1500]] highlight in pink [[slnc 1500]]")
    defer { try? FileManager.default.removeItem(at: file) }
    var phrases: [String] = []
    for try await words in AppleTranscriber(audio: Recording(file: file), style: .commands, settings: settings).transcribe() {
        guard case .phrase(let phrase) = words else { continue }
        phrases.append(plain(phrase))
        if phrases.count == 5 { break }
    }
    #expect(phrases == ["go to the end", "unbold", "italicize the previous sentence", "undo", "highlight in pink"])
}

/// This recognizer writes most marks as characters.
@Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
func marksArriveAsCommands() async throws {
    let file = try Recording.saying("comma [[slnc 1500]] new line [[slnc 1500]] question mark [[slnc 1500]] add a comma [[slnc 1500]] select last word [[slnc 1500]]")
    defer { try? FileManager.default.removeItem(at: file) }
    var codes: [String] = []
    for try await words in AppleTranscriber(audio: Recording(file: file), style: .commands, settings: settings).transcribe() {
        guard case .phrase(let phrase) = words else { continue }
        codes += try await CommandReader().read(phrase).map(\.code)
        if codes.count == 5 { break }
    }
    #expect(codes == ["marks.comma", "marks.new-line", "marks.question-mark", "marks.comma", "select.unit | word last"])
}

@Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
func styleCanChangeWhileListening() async throws {
    let file = try Recording.saying("We had a wonderful time at the lake [[slnc 900]] comma [[slnc 900]] and then we left [[slnc 900]] scratch that [[slnc 1600]] start commands [[slnc 1000]] select last word [[slnc 1500]] unbold [[slnc 1500]]")
    defer { try? FileManager.default.removeItem(at: file) }
    let transcriber = AppleTranscriber(audio: Recording(file: file), style: .text, settings: settings)
    var phrases: [String] = []
    var unfinished: [String] = []
    for try await words in transcriber.transcribe() {
        guard case .phrase(let phrase) = words else {
            if case .unfinished(let text) = words, phrases.isEmpty { unfinished.append(text) }
            continue
        }
        phrases.append(phrase)
        if ["start commands", "start command"].contains(plain(phrase)) { transcriber.change(to: .commands, isSpoken: true) }
        if plain(phrase) == "unbold" { break }
    }
    #expect(unfinished.contains("We had a wonderful"), "Words show up before the sentence ends")
    #expect(phrases.map { $0.trimmingCharacters(in: [".", " "]).lowercased() }.map { $0 == "start command" ? "start commands" : $0 }
        == ["we had a wonderful time at the lake", ",", "and then we left", "scratch that", "start commands", "select last word", "unbold"])
}

private func heard(_ words: (String, Double, Double)...) -> Recognizer.Heard {
    .init(text: words.map(\.0).joined(), isFinal: true, end: words.last?.2 ?? 0, words: words.map { .init(text: $0.0, start: $0.1, end: $0.2) })
}

@Test func phrasesAreCutAtSilence() {
    let quick = QuickPhrases(["scratch that", "undo", "undo that"])
    #expect(quick.split(heard(("She ", 0, 0.5), ("left", 0.5, 1), (", ", 1.4, 1.4), ("scratch ", 1.4, 1.8), ("that", 1.8, 2))) == ["She left", "scratch that"])
    #expect(quick.split(heard(("I ", 0, 0.5), ("undo", 0.6, 1))) == ["I undo"], "There is no silence before it")
    #expect(quick.split(heard(("one ", 0, 0.5), ("two ", 1, 1.4), ("three", 2.4, 3))) == ["one two three"])
    #expect(quick.split(heard(("one ", 0, 0.5), ("two ", 1, 1.4), ("three", 2.4, 3)), atSilenceOf: 0.7) == ["one two", "three"])
    let paragraphs = heard(("one ", 0, 0.5), ("two", 0.5, 1), ("\n\n", 1, 1.5), ("three ", 1.5, 2), ("four", 2, 2.5))
    #expect(quick.split(paragraphs, atSilenceOf: 0.7) == ["one two", "\n\n", "three four"], "Undoing takes back one at a time")
    #expect(quick.split(paragraphs) == ["one two\n\nthree four"], "Commands belong together")
    #expect(quick.ending(of: "She left scratch that") == .complete)
    #expect(quick.ending(of: "She left, undo") == .canGoOn)
    #expect(quick.ending(of: "She undid that") == nil)
}

/// The recognizer often finishes several sentences at once. The breaks between them once got lost.
@Test func lineBreaksSurviveCutting() {
    func run(_ text: String, _ start: Double?, _ end: Double = 0) -> AttributedString {
        var run = AttributedString(text)
        if let start { run.audioTimeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 1000), end: CMTime(seconds: end, preferredTimescale: 1000)) }
        return run
    }
    // What it really sent for "The lake was quiet, new paragraph, my sister came, new line, and we ate".
    let text = run("The ", 0, 0.12) + run("lake ", 0.12, 0.36) + run("was ", 0.36, 0.54) + run("quiet", 0.54, 1.08) + run(".", 1.95, 1.95) + run("\n\n", 1.95, 2.97)
        + run("My ", 3.84, 4.08) + run("sister ", 4.08, 4.53) + run("came", 4.53, 5.04) + run(".", 5.79, 5.79) + run("\n", 5.79, 6.57)
        + run("And", 7.32, 7.53) + run(" ", nil) + run("we", 7.53, 7.71) + run(" ", 7.71, 7.71) + run("ate", 7.71, 8.1)
    let heard = Recognizer.Heard(text, isFinal: true, end: 8.1)
    #expect(heard.words.map(\.text).joined() == heard.text)
    #expect(QuickPhrases([]).split(heard, atSilenceOf: 0.7) == ["The lake was quiet.", "\n\n", "My sister came.", "\n", "And we ate"])
}

@Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
func newParagraphsArriveWithOtherSentences() async throws {
    let file = try Recording.saying("We ate lunch period new paragraph They slept period [[slnc 900]] new line [[slnc 900]] Then we left [[slnc 2500]]")
    defer { try? FileManager.default.removeItem(at: file) }
    var text = ""
    for try await words in AppleTranscriber(audio: Recording(file: file), style: .text, settings: settings).transcribe() {
        if case .phrase(let phrase) = words { text += phrase }
    }
    #expect(text.filter { $0.isNewline }.count == 3, "\(text)")
}

/// Ending a phrase early also ends a word that has just started. Another recognizer hears it again.
@Test func halfHeardWordsAreTakenAway() {
    func cut(_ item: Recognizer.Heard, after text: String, _ end: Double) -> String {
        var item = item
        let isCut = item.removeWords(after: .init(text: text, isFinal: false, end: end))
        return item.text + (isCut ? "|" : "")
    }
    let scratch = heard(("scratch ", 1, 1.4), ("that", 1.4, 1.8), (".", 2.6, 2.6), (" or", 2.6, 2.8))
    #expect(cut(scratch, after: "Scratch that", 2.7) == "scratch that.|", "It can start before the end that was reported")
    #expect(cut(scratch, after: "scratch hat", 2.2) == "scratch that.|", "The words can still change")
    #expect(cut(scratch, after: "scratch that or", 2.8) == "scratch that. or")
    // Really sent for "dictation mode", and then "yesterday".
    #expect(cut(heard(("dictation mode ", 0.81, 1.86), ("yesterday", 2.01, 2.7)), after: "Dictation mode", 2.16) == "dictation mode |")
    #expect(cut(heard(("select ", 0, 0.4), ("last ", 0.4, 0.7), ("word", 0.7, 1.1)), after: "select last", 0.7) == "select last word", "It was only late")
}

/// Commands that follow each other quickly once lost their first word.
@Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
func quickCommandsKeepTheirStart() async throws {
    let file = try Recording.saying("select last word [[slnc 900]] bold [[slnc 900]] go to the end [[slnc 900]] undo [[slnc 1500]]")
    defer { try? FileManager.default.removeItem(at: file) }
    var phrases: [String] = []
    for try await words in AppleTranscriber(audio: Recording(file: file), style: .commands, settings: settings).transcribe() {
        guard case .phrase(let phrase) = words else { continue }
        phrases.append(plain(phrase))
        if phrases.count == 4 { break }
    }
    #expect(phrases == ["select last word", "bold", "go to the end", "undo"])
}
