import Foundation
import Synchronization

/// What the file holds. An export has the same format, and says more about where it comes from.
struct LogContents: Codable, Sendable {
    /// Raise this when older versions could not read the file any more.
    static let currentFormat = 1

    var format = currentFormat
    var exported: Date?
    var system: String?
    var app: [String: String]?
    var attempts: [Attempt]
    var problems: [Problem]
    var events: [AppEvent]

    private static let dates = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    func encoded(readable: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = readable ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Self.dates))
        }
        return try encoder.encode(self)
    }

    init(attempts: [Attempt], problems: [Problem], events: [AppEvent]) {
        self.attempts = attempts
        self.problems = problems
        self.events = events
    }

    init(decoding data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            try Date(decoder.singleValueContainer().decode(String.self), strategy: Self.dates)
        }
        self = try decoder.decode(Self.self, from: data)
        guard format <= Self.currentFormat else { throw CocoaError(.fileReadUnknown) }
    }
}

/// Writes in the background, in order. If entries come faster than that, only the newest state is written.
final class LogFile: Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "DiagnosticLog", qos: .utility)
    private let waiting = Mutex<LogContents?>(nil)

    init(url: URL) { self.url = url }

    /// Returns `nil` if there is no file yet. A file that cannot be read is put aside, not overwritten.
    func read() throws -> LogContents? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try LogContents(decoding: Data(contentsOf: url))
        } catch {
            let name = url.deletingPathExtension().lastPathComponent
            let aside = url.deletingLastPathComponent().appending(path: "\(name) unreadable \(UUID().uuidString.prefix(8)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            throw error
        }
    }

    func write(_ contents: LogContents, completion: @escaping @Sendable (String?) -> Void) {
        waiting.withLock { $0 = contents }
        queue.async { [self] in
            guard let contents = waiting.withLock({ state in defer { state = nil }; return state }) else { return }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try contents.encoded().write(to: url, options: .atomic)
                completion(nil)
            } catch {
                completion(error.localizedDescription)
            }
        }
    }

    func finish() { queue.sync {} }
}
