import DiagnosticLog
import Foundation
import LayaModel
import Observation
import VoiceCommands

/// The models that can understand voice commands. This is the only place that lists them.
///
/// Trained models are in the app's `VoiceModels` folder, and each one there becomes a choice in
/// Settings > Voice. To support another kind of model, add its file extension to
/// `load`. `tools/voice-model/README.md` explains how to make one.
@MainActor @Observable
final class VoiceModels {
    struct Model {
        let id: String
        let title: String
        let load: @Sendable () async throws -> CommandReader
    }

    static let shared = VoiceModels()
    private static let setting = "VoiceModel"

    let all: [Model]
    @ObservationIgnored private var loading: (id: String, task: Task<CommandReader, any Error>)?

    private init() {
        let folder = Bundle.main.url(forResource: "VoiceModels", withExtension: nil)
        let files = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        // "Laya 10" comes before "Laya 9", and "Laya 4.1" before "Laya 4".
        func name(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent }
        all = files.sorted { name($0).localizedStandardCompare(name($1)) == .orderedDescending }.compactMap(Self.trained)
            + [Model(id: "keywords", title: "Keywords Only") { CommandReader() }]
    }

    private static func trained(_ file: URL) -> Model? {
        let name = file.deletingPathExtension().lastPathComponent
        switch file.pathExtension {
        case LayaModel.fileExtension:
            return Model(id: file.lastPathComponent, title: name) {
                let model = try await LayaModel(contentsOf: file)
                try await model.warmUp()
                var tuning = VoiceTuning()
                tuning.knowsOnlyListedWords = false
                tuning.askBelow = model.settings.askBelow
                return CommandReader(model: model, tuning: tuning)
            }
        default: return nil
        }
    }

    /// The model in use: the chosen one, or the newest trained one.
    var chosen: Model {
        access(keyPath: \.chosen)
        let id = UserDefaults.standard.string(forKey: Self.setting)
        return all.first { $0.id == id } ?? all[0]
    }

    func choose(_ id: String) {
        guard id != chosen.id else { return }
        withMutation(keyPath: \.chosen) { UserDefaults.standard.set(id, forKey: Self.setting) }
        Task { _ = try? await reader() }
    }

    /// Loads the chosen model the first time, and drops the one before it.
    func reader() async throws -> CommandReader {
        let chosen = chosen
        if let loading, loading.id == chosen.id { return try await loading.task.value }
        let task = Task.detached { try await chosen.load() }
        loading = (chosen.id, task)
        let start = ContinuousClock.now
        do {
            let reader = try await task.value
            let seconds = ((ContinuousClock.now - start) / .seconds(1)).formatted(.number.precision(.fractionLength(1)))
            Diagnostics.shared.log.add(AppEvent(title: "Voice model loaded", message: "\(chosen.title), in \(seconds) s"))
            return reader
        } catch {
            Diagnostics.shared.log.add(AppEvent(title: "Voice model did not load", message: "\(chosen.title): \(error.localizedDescription)", isError: true))
            // Try again next time.
            if loading?.id == chosen.id { loading = nil }
            throw error
        }
    }
}
