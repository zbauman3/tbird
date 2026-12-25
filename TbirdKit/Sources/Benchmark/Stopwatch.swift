import Foundation

/// Runs things several times, and prints how long they take.
@MainActor
final class Stopwatch {
    struct Result: Codable {
        let name: String
        /// In milliseconds.
        let median: Double, slowest: Double
    }

    private(set) var results: [Result] = []
    private let filter: String?
    /// How often to do everything, compared to normal. More gives a profiler time to look.
    private let repeats: Int

    init(filter: String?, repeats: Int = 1) {
        self.filter = filter
        self.repeats = repeats
    }

    func isWanted(_ name: String) -> Bool { filter.map(name.localizedCaseInsensitiveContains) ?? true }

    /// `reset` runs after each time, and is not measured.
    func measure(_ name: String, times: Int = 15, _ body: () throws -> Void, reset: () -> Void = {}) rethrows {
        guard isWanted(name) else { return }
        var durations: [Double] = []
        for _ in 0..<times * repeats {
            let start = ContinuousClock.now
            try autoreleasepool { try body() }
            durations.append((ContinuousClock.now - start) / .milliseconds(1))
            reset()
        }
        add(name, durations)
    }

    /// Also shows how long the app could not react to anything at a stretch, if `showsBlocking` is on.
    func measure(
        _ name: String, times: Int = 15, showsBlocking: Bool = false, _ body: () async throws -> Void, reset: () -> Void = {}
    ) async rethrows {
        guard isWanted(name) else { return }
        var durations: [Double] = [], blocks: [Double] = []
        for _ in 0..<times * repeats {
            let watcher = showsBlocking ? Task { await longestBlock() } : nil
            await Task.yield()
            let start = ContinuousClock.now
            try await body()
            durations.append((ContinuousClock.now - start) / .milliseconds(1))
            watcher?.cancel()
            if let watcher { blocks.append(await watcher.value) }
            reset()
        }
        add(name, durations)
        if showsBlocking { add("  … of that, the app is busy for", blocks) }
    }

    /// The longest time that the main thread did not get to other work, until the task is canceled.
    private func longestBlock() async -> Double {
        var longest = 0.0
        while !Task.isCancelled {
            let start = ContinuousClock.now
            try? await Task.sleep(for: .milliseconds(1))
            longest = max(longest, (ContinuousClock.now - start) / .milliseconds(1) - 1)
        }
        return longest
    }

    func add(_ name: String, _ durations: [Double]) {
        let sorted = durations.sorted()
        let result = Result(name: name, median: sorted[sorted.count / 2], slowest: sorted.last!)
        results.append(result)
        print(name.padding(toLength: 52, withPad: " ", startingAt: 0), Self.format(result.median), Self.format(result.slowest))
        fflush(stdout)
    }

    static func format(_ value: Double) -> String { String(format: "%10.2f", value) }
}

/// The memory that is in use by objects and values, in megabytes.
func memoryInUse() -> Double {
    var statistics = malloc_statistics_t()
    malloc_zone_statistics(nil, &statistics)
    return Double(statistics.size_in_use) / 1_048_576
}
