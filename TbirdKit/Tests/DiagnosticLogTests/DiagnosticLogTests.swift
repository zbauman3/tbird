import Foundation
import Testing
@testable import DiagnosticLog

@MainActor
@Suite struct DiagnosticLogTests {
    private func attempt(_ input: String, _ status: Attempt.Status, in scope: String = "A", at seconds: Double = 0) -> Attempt {
        Attempt(date: Date(timeIntervalSince1970: 1_000 + seconds), scope: scope, input: input, status: status, result: status.rawValue, message: "")
    }

    private func withFile(_ body: (URL) throws -> Void) rethrows {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appending(path: "Log.json"))
    }

    @Test func aProblemKeepsRetriesAndTheNextThatWorked() throws {
        let log = DiagnosticLog(url: nil)
        log.add(attempt("bolt", .failed, at: 0))
        log.add(attempt("bald", .failed, at: 2))
        log.add(attempt("bold?", .other, at: 3))
        log.add(attempt("bold", .worked, at: 5))
        log.add(attempt("italic", .worked, at: 6))
        let problem = try #require(log.problems.first)
        #expect(log.problems.count == 1)
        #expect(problem.trigger.input == "bolt")
        #expect(problem.failedRetries.map(\.input) == ["bald"])
        #expect(problem.nextThatWorked?.input == "bold")
        #expect(problem.secondsUntilThen == 5)
        #expect(log.problem(with: log.attempts[1]) == problem)
        log.add(attempt("undo", .failed, at: 7))
        #expect(log.problems.count == 2, "A failure after something worked is a new problem")
    }

    @Test func scopesAreSeparate() {
        let log = DiagnosticLog(url: nil)
        log.add(attempt("bolt", .failed, in: "A"))
        log.add(attempt("bold", .worked, in: "B"))
        log.add(attempt("under", .failed, in: "B"))
        #expect(log.problems.map(\.trigger.input) == ["bolt", "under"])
        #expect(log.problems.allSatisfy { $0.nextThatWorked == nil })
    }

    @Test func manyFailuresInARowAreSeveralProblems() {
        var limits = DiagnosticLog.Limits()
        limits.failuresPerProblem = 2
        let log = DiagnosticLog(url: nil, limits: limits)
        for number in 1...5 { log.add(attempt("\(number)", .failed)) }
        log.add(attempt("bold", .worked))
        #expect(log.problems.map { $0.failures.count } == [2, 2, 1])
        #expect(log.problems.allSatisfy { $0.nextThatWorked?.input == "bold" })
    }

    @Test func keepsTheLast500OfEach() {
        let log = DiagnosticLog(url: nil)
        log.add(attempt("first problem", .failed))
        for number in 1...600 { log.add(attempt("\(number)", .worked)) }
        #expect(log.attempts.count == 500)
        #expect(log.attempts.first?.input == "101")
        #expect(log.problems.count == 1, "Attempts that worked do not push out problems")
        for number in 1...600 {
            log.add(attempt("failed \(number)", .failed))
            log.add(attempt("worked", .worked))
            log.add(AppEvent(title: "\(number)"))
        }
        #expect(log.problems.count == 500)
        #expect(log.problems.first?.trigger.input == "failed 101")
        #expect(log.events.count == 500)
    }

    @Test func survivesARestart() throws {
        withFile { url in
            let log = DiagnosticLog(url: url, context: ["version": "0.1.0"])
            log.add(attempt("bolt", .failed))
            log.add(attempt("bold", .worked, at: 1.25))
            log.add(AppEvent(date: Date(timeIntervalSince1970: 5), title: "Microphone", message: "Unplugged", isError: true))
            log.finishSaving()
            let again = DiagnosticLog(url: url, context: ["version": "0.2.0"])
            #expect(again.attempts == log.attempts)
            #expect(again.problems == log.problems)
            #expect(again.events == log.events)
            again.add(attempt("italic", .worked))
            #expect(again.attempts.map { $0.details["version"] } == ["0.1.0", "0.1.0", "0.2.0"])
        }
    }

    @Test func putsAnUnreadableFileAside() throws {
        try withFile { url in
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("broken".utf8).write(to: url)
            let log = DiagnosticLog(url: url)
            #expect(log.attempts.isEmpty && log.failure != nil)
            log.add(attempt("bold", .worked))
            log.finishSaving()
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            #expect(files.count == 2)
            #expect(try files.contains { try Data(contentsOf: $0) == Data("broken".utf8) })
        }
    }

    @Test func exportsOneReadableFile() throws {
        let log = DiagnosticLog(url: nil, context: ["version": "0.1.0"])
        log.add(attempt("bolt", .failed))
        log.add(attempt("bold", .worked, at: 3))
        let contents = try LogContents(decoding: log.exported())
        #expect(contents.attempts.count == 2)
        #expect(contents.problems.first?.nextThatWorked?.input == "bold")
        #expect(contents.app == ["version": "0.1.0"])
        #expect(contents.system != nil && contents.exported != nil)
    }
}
