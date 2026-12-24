import Decisions
import DiagnosticLog
import EditorCore
import Foundation
import SpeechInput
import Testing
@testable import VoiceCommands
@testable import VoiceUI

@MainActor
@Suite struct VoiceRecorderTests {
    let recorder = VoiceRecorder(log: DiagnosticLog(url: nil, context: ["version": "0.1.0"]))
    let voice: VoiceSession
    let microphone = TypedTranscriber()

    init() {
        let editor = EditorSession(document: RichDocument(text: "One two."))
        voice = VoiceSession(editor: editor, source: { AsyncThrowingStream { _ in } }, microphone: { [microphone] in microphone.transcribe() })
        voice.mode = .command
        recorder.follow(voice)
    }

    private var log: DiagnosticLog { recorder.log }

    private func say(_ phrases: String...) async {
        for phrase in phrases { await voice.receive(phrase) }
    }

    @Test func keepsWhatWentWrongAndWhatWorkedNext() async throws {
        await say("copy that", "flibber the wug", "select last word")
        #expect(log.attempts.map(\.result) == ["refused", "notUnderstood", "done"])
        let problem = try #require(log.problems.first)
        #expect(problem.failures.map(\.input) == ["copy that", "flibber the wug"])
        #expect(problem.nextThatWorked?.details["command"] == "select.unit | word last")
        #expect(problem.trigger.message.contains("Nothing is selected"))
        #expect(problem.trigger.details["version"] == "0.1.0")
        #expect(problem.trigger.details["model"] == "Keywords")
        #expect(problem.trigger.seconds != nil)
    }

    @Test func aNoIsAProblemWithTheCommandThatWasMeant() async throws {
        await say("delete everything", "no")
        #expect(log.attempts.map(\.result) == ["asked", "declined"])
        let trigger = try #require(log.problems.first?.trigger)
        #expect(trigger.details["answer to"] == "delete everything")
        #expect(trigger.details["command"] == log.attempts[0].details["command"])
        await say("delete everything", "yes")
        #expect(log.problems.first?.nextThatWorked?.input == "yes")
        #expect(log.problems.count == 1)
    }

    @Test func neverKeepsDictation() async throws {
        await say("dictation mode", "my secret plan", "scratch that", "command mode", "help")
        #expect(log.attempts.map(\.input) == ["dictation mode", "scratch that", "command mode", "help"])
        #expect(log.attempts.map(\.status) == [.worked, .worked, .worked, .other])
        #expect(try !String(decoding: log.exported(), as: UTF8.self).contains("secret"))
    }

    @Test func knowsAModelThatDoesNotWork() async {
        struct Failure: LocalizedError { var errorDescription: String? { "No model" } }
        voice.prepareReader = { throw Failure() }
        await say("bold")
        #expect(log.problems.first?.trigger.result == "error")
        #expect(log.problems.first?.trigger.message.contains("No model") == true)
    }

    @Test func tellsTheMicrophoneFromTyping() async throws {
        voice.startListening(withMicrophone: true)
        #expect(recorder.listening === voice)
        for _ in 0..<300 where log.attempts.isEmpty {
            microphone.say("bold")
            try await Task.sleep(for: .milliseconds(10))
        }
        await say("italic")
        #expect(log.attempts.first?.details["source"] == "microphone")
        #expect(log.attempts.last?.details["source"] == "simulated")
        voice.stopListening()
        voice.stopListening()
        #expect(recorder.listening == nil)
        #expect(log.events.map(\.title) == ["Started listening", "Stopped listening"])
    }

    @Test func recordsWhySpeechStopped() async throws {
        struct Unplugged: LocalizedError { var errorDescription: String? { "Unplugged" } }
        let broken = VoiceSession(editor: EditorSession()) { AsyncThrowingStream { $0.finish(throwing: Unplugged()) } }
        recorder.follow(broken)
        broken.startListening()
        for _ in 0..<300 where log.events.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(log.events.last?.message == "Unplugged")
        #expect(log.events.last?.isError == true)
    }

    @Test func filtersRows() async {
        await say("copy that", "select last word", "bold")
        log.add(AppEvent(title: "Model loaded"))
        log.add(AppEvent(title: "Microphone lost", isError: true))
        func count(_ onlyProblems: Bool, _ search: String = "") -> Int { DebugLogRow.rows(of: log, onlyProblems: onlyProblems, search: search).count }
        #expect(count(false) == 5)
        #expect(count(true) == 2)
        #expect(count(false, "style.bold") == 1)
        #expect(count(true, "bold") == 0)
    }
}
