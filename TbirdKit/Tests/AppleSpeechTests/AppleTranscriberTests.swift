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
    settings.handovers = [.text: VoiceControl.handovers(from: .dictation), .commands: VoiceControl.handovers(from: .command)]
    settings.wordsBeforeNames = VoiceControl.wordsBeforeNames
    return settings
}

private func plain(_ phrase: String) -> String { phrase.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " } }

/// One at a time, as in the app. When several recognizers of macOS run at once, they cut phrases in other places.
@Suite(.serialized) struct AppleTranscriberTests {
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
            guard case .phrase(let phrase, _) = words else { continue }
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
            guard case .phrase(let phrase, _) = words else { continue }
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
            guard case .phrase(let phrase, _) = words else {
                if case .unfinished(let text, _) = words, phrases.isEmpty { unfinished.append(text) }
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

    private func heard(_ words: (String, Double, Double)...) -> Recognizer.Heard { heardWords(words) }

    private func heardWords(_ words: [(String, Double, Double)]) -> Recognizer.Heard {
        .init(text: words.map(\.0).joined(), isFinal: true, end: words.last?.2 ?? 0, words: words.map { .init(text: $0.0, start: $0.1, end: $0.2) })
    }

    @Test func phrasesAreCutAtSilence() {
        let quick = QuickPhrases(["scratch that", "undo", "undo that"])
        func split(_ heard: Recognizer.Heard, atSilenceOf length: Double? = nil) -> [String] { quick.split(heard, atSilenceOf: length).map { $0.text.trimmingCharacters(in: .whitespaces) } }
        #expect(split(heard(("She ", 0, 0.5), ("left", 0.5, 1), ("scratch ", 1.4, 1.8), ("that", 1.8, 2))) == ["She left", "scratch that"])
        #expect(split(heard(("I ", 0, 0.5), ("undo", 0.6, 1))) == ["I undo"], "There is no silence before it")
        #expect(split(heard(("one ", 0, 0.5), ("two ", 1, 1.4), ("three", 2.4, 3))) == ["one two three"])
        #expect(split(heard(("one ", 0, 0.5), ("two ", 1, 1.4), ("three", 2.4, 3)), atSilenceOf: 0.7) == ["one two", "three"])
        #expect(split(heard(("home", 0, 0.5), (", ", 0.5, 0.9), ("scratch ", 1.4, 1.8), ("that", 1.8, 2))) == ["home,", "scratch that"], "Someone said that comma")
        let paragraphs = heard(("one ", 0, 0.5), ("two", 0.5, 1), ("\n\n", 1, 1.5), ("three ", 1.5, 2), ("four", 2, 2.5))
        #expect(split(paragraphs, atSilenceOf: 0.7) == ["one two", "\n\n", "three four"], "Undoing takes back one at a time")
        #expect(split(paragraphs) == ["one two\n\nthree four"], "Commands belong together")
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
        // Like what it sent for "The lake was quiet period new paragraph my sister came period new line and we ate".
        let text = run("The ", 0, 0.12) + run("lake ", 0.12, 0.36) + run("was ", 0.36, 0.54) + run("quiet", 0.54, 1.08) + run(".", 1.08, 1.95) + run("\n\n", 1.95, 2.97)
            + run("My ", 3.84, 4.08) + run("sister ", 4.08, 4.53) + run("came", 4.53, 5.04) + run(".", 5.04, 5.79) + run("\n", 5.79, 6.57)
            + run("And", 7.32, 7.53) + run(" ", nil) + run("we", 7.53, 7.71) + run(" ", 7.71, 7.71) + run("ate", 7.71, 8.1)
        let heard = Recognizer.Heard(text, isFinal: true, end: 8.1)
        #expect(heard.words.map(\.text).joined() == heard.text)
        #expect(QuickPhrases([]).split(heard, atSilenceOf: 0.7).map { $0.text.trimmingCharacters(in: .whitespaces) } == ["The lake was quiet.", "\n\n", "My sister came.", "\n", "And we ate"])
    }

    @Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
    func newParagraphsArriveWithOtherSentences() async throws {
        let file = try Recording.saying("We ate lunch period new paragraph They slept period [[slnc 900]] new line [[slnc 900]] Then we left [[slnc 2500]]")
        defer { try? FileManager.default.removeItem(at: file) }
        var text = ""
        for try await words in AppleTranscriber(audio: Recording(file: file), style: .text, settings: settings).transcribe() {
            if case .phrase(let phrase, _) = words { text += phrase }
        }
        #expect(text.filter { $0.isNewline }.count == 3, "\(text)")
    }

    @Test func wordsKnowWhenTheyWereSaid() {
        let now = SuspendingClock.now
        let starts = heard((" She ", 0, 0.5), ("left", 0.5, 1), ("\n", 1, 1.5), (" ", 1.5, 1.6), ("and ", 2, 2.5)).starts(since: now)
        #expect(starts == [(0, 0), (4, 0.5), (8, 1), (10, 2)].map { WordStart(position: $0.0, time: now + .seconds($0.1)) }, "In “She left\n and”")
        #expect(heard(("She", 0, 1)).starts(since: nil).isEmpty)
    }

    @Test func unfinishedWordsGetTimesWhenTheyArrive() {
        var arrivals = Arrivals()
        func starts(_ text: String, _ end: Double) -> [Double] { arrivals.timed(.init(text: text, isFinal: false, end: end, words: [.init(text: text, start: 1, end: end)])).words.map { ($0.start * 100).rounded() / 100 } }
        #expect(starts(" I", 1.2) == [1], "Not before the first one began")
        #expect(starts(" I was walking", 2) == [1, 1.33, 1.55], "The first new one took a while, so it began earlier")
        #expect(starts(" I walked", 2.5) == [1, 1.33])
        #expect(starts(" I walked home, slowly", 3) == [1, 1.33, 2.33, 2.55])
    }

    /// Otherwise, a word that looked bold on screen would lose that when the phrase is final.
    @Test func finalWordsKeepTheTimesTheyHadOnScreen() {
        /// The words with their times on screen, and then the same for the final text.
        func times(_ shown: [(String, Double)], _ final: (String, Double, Double)...) -> [String] {
            var arrivals = Arrivals(), item = heardWords(final)
            for (text, end) in shown { _ = arrivals.timed(.init(text: text, isFinal: false, end: end, words: [.init(text: text, start: 1, end: end)])) }
            arrivals.keepTimes(in: &item)
            let beginning = SuspendingClock.now
            return item.starts(since: beginning).map { "\($0.position) \((beginning.duration(to: $0.time) / .seconds(1) * 100).rounded() / 100)" }
        }
        let shown = [(" I", 1.2), (" I walk", 2), (" I walk home", 3)]
        #expect(times(shown, ("I ", 1, 1.3), ("walk ", 1.6, 2), ("home", 2.6, 3)) == ["0 1.0", "2 1.33", "7 2.33"])
        #expect(times(shown, ("I ", 1, 1.3), ("walked ", 1.6, 2), ("home", 2.6, 3)) == ["0 1.0", "2 1.33", "9 2.33"], "A word can change")
        #expect(times(shown, ("I walk ", 1, 2), ("home", 2.6, 3)) == ["0 1.0", "2 1.33", "7 2.33"], "Several words can have one time")
        #expect(times(shown, ("I ", 1, 1.3), ("walk", 1.6, 2), (", ", 2.1, 2.4), ("home", 2.6, 3)) == ["0 1.0", "2 1.33", "6 1.33", "8 2.33"], "A comma belongs to its word")
        #expect(times(shown, ("I ", 1, 1.3), ("walk ", 1.6, 2), ("home ", 2.6, 3), ("now", 3.1, 3.4)) == ["0 1.0", "2 1.33", "7 2.33", "12 3.1"], "The last word was not on screen")
        #expect(times([], ("I ", 1, 1.3), ("walk", 1.6, 2)) == ["0 1.0", "2 1.6"], "Nothing was on screen")
    }

    /// Someone who turns on bold means the words from then on, but words arrive up to 2 seconds late.
    @Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
    func timesAreThoseOfTheVoice() async throws {
        let file = try Recording.saying("We had lunch [[slnc 2000]] banana [[slnc 2500]]")
        defer { try? FileManager.default.removeItem(at: file) }
        // Where the sound itself begins, and where it begins again after the pause.
        let audio = try AVAudioFile(forReading: file), rate = audio.processingFormat.sampleRate
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)))
        try audio.read(into: buffer)
        let samples = try #require(buffer.floatChannelData?[0])
        let loud = (0..<Int(buffer.frameLength)).filter { abs(samples[$0]) > 0.02 }.map { Double($0) / rate }
        let again = try #require(zip(loud, loud.dropFirst()).first { $1 - $0 > 1 }).1
        let pause = again - loud[0]

        let start = SuspendingClock.now
        var said: [String: Double] = [:], shown: [String: Double] = [:]
        for try await words in AppleTranscriber(audio: Recording(file: file), style: .text, settings: settings).transcribe() {
            func times(_ text: String, _ starts: [WordStart]) -> [String: Double] {
                Dictionary(starts.map { (plain(String(text.dropFirst($0.position).prefix { !$0.isWhitespace })), start.duration(to: $0.time) / .seconds(1)) }) { $1 }
            }
            switch words {
            case .unfinished(let text, let starts): shown.merge(times(text, starts)) { $1 }
            case .phrase(let text, let starts): said.merge(times(text, starts)) { $1 }
            }
        }
        #expect(Set(said.keys).isSuperset(of: ["we", "had", "lunch", "banana"]), "\(said)")
        #expect(abs((said["banana"] ?? 0) - (said["we"] ?? 0) - pause) < 0.5, "\(said), and \(pause) s in the sound")
        for (word, time) in said { #expect(shown[word].map { abs($0 - time) < 0.001 } == true, "\(word) had another time on screen: \(shown), \(said)") }
    }

    /// Three things that would get punctuation of their own from other settings: a long pause in a sentence,
    /// a question, and a sentence that starts after a pause.
    @Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
    func onlySaidPunctuationIsWritten() async throws {
        let file = try Recording.saying("I was walking through [[slnc 3000]] a forest [[slnc 1200]] comma [[slnc 1200]] How are you today? [[slnc 1500]] And then we left [[slnc 2500]]")
        defer { try? FileManager.default.removeItem(at: file) }
        var phrases: [String] = []
        for try await words in AppleTranscriber(audio: Recording(file: file), style: .text, settings: settings).transcribe() {
            if case .phrase(let phrase, _) = words { phrases.append(phrase) }
        }
        let text = phrases.joined(separator: " ")
        #expect(text.filter { $0.isPunctuation } == ",", "\(text)")
        #expect(plain(text).split(separator: " ").joined(separator: " ").lowercased() == "i was walking through a forest how are you today and then we left")
    }

    /// Ending a phrase early also ends a word that has just started. Another recognizer hears it again.
    @Test func halfHeardWordsAreTakenAway() {
        func cut(_ item: Recognizer.Heard, after text: String, _ end: Double) -> String {
            var item = item
            let isCut = item.removeWords(after: .init(text: text, isFinal: false, end: end))
            return item.text + (isCut ? "|" : "")
        }
        let scratch = heard(("scratch ", 1, 1.4), ("that ", 1.4, 1.8), ("or", 2.6, 2.8))
        #expect(cut(scratch, after: "Scratch that", 2.7) == "scratch that |", "It can start before the end that was reported")
        #expect(cut(scratch, after: "scratch hat", 2.2) == "scratch that |", "The words can still change")
        #expect(cut(scratch, after: "scratch that or", 2.8) == "scratch that or")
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
            guard case .phrase(let phrase, _) = words else { continue }
            phrases.append(plain(phrase))
            if phrases.count == 4 { break }
        }
        #expect(phrases == ["select last word", "bold", "go to the end", "undo"])
    }

    @Test func modePhrasesNeedNoPauseAfterThem() {
        let command = QuickPhrases(["command mode", "switch to command mode"], notAfter: ["the"])
        func first(_ words: (String, Double, Double)...) -> String? {
            let item = Recognizer.Heard(text: words.map(\.0).joined(), isFinal: true, end: words.last!.2, words: words.map { .init(text: $0.0, start: $0.1, end: $0.2) })
            return command.first(in: item).map { item.part($0.words).text.trimmingCharacters(in: .whitespaces) + ($0.isApart ? "" : " (text)") }
        }
        #expect(first(("lake", 0, 1), ("\n", 1, 1.2), ("command mode ", 1.2, 2), ("bold", 2, 2.5)) == "command mode", "A line break ends the words before it")
        #expect(first(("home", 0, 1), (", ", 1, 1.4), ("command mode ", 1.6, 2.4), ("bold", 2.4, 3)) == "command mode", "The comma was said, and stays with the text")
        #expect(first(("lake ", 0, 1), ("switch ", 1.1, 1.4), ("to ", 1.4, 1.5), ("command ", 1.5, 2), ("mode ", 2, 2.4), ("bold", 2.4, 3)) == "switch to command mode")
        #expect(first(("like ", 0, 1), ("command mode ", 1, 2), ("because", 2, 2.5)) == "command mode (text)")
        #expect(first(("the ", 0, 1), ("command mode ", 1.2, 2), ("is", 2, 2.5)) == nil)
        #expect(command.isIn("We left, command mode bold") && !command.isIn("We left the command mode on"))
        #expect(command.missing(from: heard(("left ", 0, 1), ("command", 1.2, 2)), heardIn: heard(("left ", 0, 1), ("command mode", 1.2, 2))) == "mode")
    }

    @Test func silencesAreFoundInTheSound() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        var sound = RecentSound()
        // Half a second of speech, 0.2 s of a quiet room, and speech again, in chunks of 0.1 s.
        for chunk in 0..<12 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600))
            buffer.frameLength = 1600
            let level: Float = (5..<7).contains(chunk) ? 0.002 : 0.3
            for index in 0..<1600 { buffer.floatChannelData![0][index] = level * sin(Float(index) / 5) }
            sound.add(AVReadOnlyAudioPCMBuffer(copying: buffer))
        }
        let silence = try #require(sound.silence(in: 0.1..<1.2, atLeast: 0.15, whileSaying: 0..<1.2))
        #expect(abs(silence.lowerBound - 0.5) < 0.02 && abs(silence.upperBound - 0.7) < 0.02)
        #expect(sound.silence(in: 0.1..<1.2, atLeast: 0.25, whileSaying: 0..<1.2) == nil)
        #expect(sound.isInTheMiddleOfAWord)
        #expect(sound.after(0.65).reduce(0) { $0 + Int($1.frameLength) } == 8800, "It starts inside a chunk")
    }

    /// Said as one passage, at the speed of ordinary speech. All of it was once written as text.
    @Test(.enabled("The speech files are not installed") { await canRecognizeSpeech() })
    func modesSwitchWithoutPauses() async throws {
        let file = try Recording.saying("[[rate 180]] We went to the lake. Command mode. Undo. Dictation mode. And then we had lunch by the water. [[slnc 2500]]")
        defer { try? FileManager.default.removeItem(at: file) }
        let transcriber = AppleTranscriber(audio: Recording(file: file), style: .text, settings: settings)
        var phrases: [String] = []
        for try await words in transcriber.transcribe() {
            guard case .phrase(let phrase, _) = words else { continue }
            phrases.append(plain(phrase))
            if phrases.last == "command mode" { transcriber.change(to: .commands, isSpoken: true) }
            if phrases.last == "dictation mode" { transcriber.change(to: .text, isSpoken: true) }
            if phrases.count == 5 { break }
        }
        #expect(phrases == ["we went to the lake", "command mode", "undo", "dictation mode", "and then we had lunch by the water"])
    }
}
