import AVFoundation

/// The last seconds of sound, to hear a part again and to find the silence between two phrases. The recognizer
/// is no help with that: it stretches a word over a short silence, and over the start of the next word.
/// All times are in seconds since the start.
struct RecentSound {
    /// Loudness is measured in short steps, so that a silence of a tenth of a second shows.
    private static let step = 0.01

    private var chunks: [(chunk: AVReadOnlyAudioPCMBuffer, start: Double, began: SuspendingClock.Instant)] = []
    private var time = 0.0

    /// `now` is when the last of its sound was heard.
    mutating func add(_ chunk: AVReadOnlyAudioPCMBuffer, at now: SuspendingClock.Instant = .now) {
        let start = time
        time += Double(chunk.frameLength) / chunk.format.sampleRate
        chunks.append((chunk, start, now - .seconds(time)))
        chunks.removeAll { $0.start < time - 5 }
    }

    /// When time 0 was, or `nil` before there is any sound. Sound can arrive late, such as when it is heard again,
    /// but never early.
    var beginning: SuspendingClock.Instant? { chunks.map(\.began).min() }

    func after(_ time: Double) -> [AVReadOnlyAudioPCMBuffer] { chunks.compactMap { $0.chunk.after(time - $0.start) } }

    /// The first silence of at least some length. It can also be shorter if it lasts until `end`.
    func silence(in range: Range<Double>, atLeast shortest: Double, whileSaying phrase: Range<Double>) -> Range<Double>? {
        let levels = levels(in: min(range.lowerBound, phrase.lowerBound)..<max(range.upperBound, phrase.upperBound))
        let quiet = quietLevel(besides: levels.filter { phrase.contains($0.time) }.map(\.level))
        guard quiet > 0 else { return nil }
        var start: Double?
        for (time, level) in levels where range.contains(time) {
            if level < quiet {
                start = start ?? time
            } else if let from = start {
                if time - from >= shortest { return from..<time }
                start = nil
            }
        }
        return start.map { $0..<max(range.upperBound, $0) }
    }

    /// Whether someone seems to be talking right now, and did not stop for a moment just before.
    var isInTheMiddleOfAWord: Bool {
        let levels = levels(in: time - 3..<time), recent = levels.suffix(15).map(\.level)
        return (recent.max() ?? 0) > quietLevel(besides: levels.map(\.level)) * 1.5
            && silence(in: time - 1.3..<time, atLeast: 0.25, whileSaying: time - 3..<time) == nil
    }

    /// What counts as silent, next to some speech. It depends on how loud this person is and on the noise in
    /// the room.
    private func quietLevel(besides speech: [Float]) -> Float {
        let sorted = speech.sorted(), all = levels(in: 0..<time).map(\.level).sorted()
        guard let loudest = sorted.last, !all.isEmpty else { return 0 }
        return max(loudest * 0.08, min(all[all.count / 10] * 2, loudest * 0.25))
    }

    private func levels(in range: Range<Double>) -> [(time: Double, level: Float)] {
        chunks.flatMap { chunk, start, _ -> [(Double, Float)] in
            let rate = chunk.format.sampleRate, size = max(Int(rate * Self.step), 1)
            guard start < range.upperBound, start + Double(chunk.frameLength) / rate > range.lowerBound else { return [] }
            let buffer = AVAudioPCMBuffer(copying: chunk)
            guard let samples = buffer.floatChannelData?[0] else { return [] }
            return Swift.stride(from: 0, to: Int(buffer.frameLength), by: size).map { first in
                let last = min(first + size, Int(buffer.frameLength))
                let sum = (first..<last).reduce(Float(0)) { $0 + samples[$1 * buffer.stride] * samples[$1 * buffer.stride] }
                return (start + Double(first) / rate, (sum / Float(last - first)).squareRoot())
            }
        }.filter { range.contains($0.0) }
    }
}

extension AVReadOnlyAudioPCMBuffer {
    /// What comes after a time in seconds, or `nil` if nothing does.
    fileprivate func after(_ time: Double) -> AVReadOnlyAudioPCMBuffer? {
        let skipped = Int(time * format.sampleRate), count = Int(frameLength)
        if skipped <= 0 { return self }
        guard skipped < count else { return nil }
        let old = AVAudioPCMBuffer(copying: self)
        guard let new = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count - skipped)),
              let from = old.floatChannelData, let to = new.floatChannelData else { return self }
        new.frameLength = AVAudioFrameCount(count - skipped)
        let channels = Int(format.channelCount), isInterleaved = format.isInterleaved
        for channel in 0..<(isInterleaved ? 1 : channels) {
            let width = isInterleaved ? channels : 1
            to[channel].update(from: from[channel] + skipped * width, count: (count - skipped) * width)
        }
        return AVReadOnlyAudioPCMBuffer(copying: new)
    }
}
