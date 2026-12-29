import SettingsWindow
import SwiftUI

/// The pages of tbird > Settings…. To add one, add a pane here.
@MainActor
enum AppSettings {
    static let window = SettingsWindow(panes: [
        SettingsPane(id: "voice", title: "Voice", symbol: "waveform") { VoiceSettings(models: .shared) },
    ])
}

private struct VoiceSettings: View {
    let models: VoiceModels

    var body: some View {
        Form {
            Section {
                Picker("Voice model", selection: Binding { models.chosen.id } set: { models.choose($0) }) {
                    ForEach(models.all, id: \.id) { Text($0.title).tag($0.id) }
                }
            } footer: {
                Text("Understands what you say in command mode. “Keywords Only” just knows the listed wordings, and does not guess.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}
