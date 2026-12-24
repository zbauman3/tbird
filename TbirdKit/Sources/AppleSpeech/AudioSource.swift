import AVFoundation

/// Where the sound comes from: a microphone, or a recording in tests.
public protocol AudioSource: Sendable {
    /// Starts recording. The stream ends when there is nothing more to hear. Recording stops when
    /// nobody reads the stream anymore.
    func record() async throws -> AsyncThrowingStream<AVReadOnlyAudioPCMBuffer, any Error>
}

/// The microphone that is chosen in System Settings.
public struct Microphone: AudioSource {
    public enum Problem: LocalizedError {
        case notAllowed, notFound, changed

        public var errorDescription: String? {
            switch self {
            case .notAllowed: "tbird may not use the microphone. Allow it in System Settings > Privacy & Security > Microphone."
            case .notFound: "There is no microphone."
            case .changed: "The microphone changed. Start listening again."
            }
        }
    }

    public init() {}

    public func record() async throws -> AsyncThrowingStream<AVReadOnlyAudioPCMBuffer, any Error> {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Problem.notAllowed }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Problem.notFound }
        let (chunks, continuation) = AsyncThrowingStream.makeStream(of: AVReadOnlyAudioPCMBuffer.self, throwing: (any Error).self)
        try engine.inputNode.installAudioTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in continuation.yield(buffer) }
        let recording = Recording(engine)
        // The engine stops by itself when, for example, headphones are plugged in.
        let changes = Task {
            for await _ in NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange).map({ _ in () }) where !recording.isRunning {
                continuation.finish(throwing: Problem.changed)
            }
        }
        continuation.onTermination = { _ in
            changes.cancel()
            recording.stop()
        }
        do {
            try recording.start()
        } catch {
            continuation.finish()
            throw error
        }
        return chunks
    }
}

/// Lets the engine be stopped from any thread.
private final class Recording: @unchecked Sendable {
    private let engine: AVAudioEngine
    private let lock = NSLock()

    init(_ engine: AVAudioEngine) { self.engine = engine }

    var isRunning: Bool { lock.withLock { engine.isRunning } }

    func start() throws {
        try lock.withLock {
            engine.prepare()
            try engine.start()
        }
    }

    func stop() {
        lock.withLock {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }
}
