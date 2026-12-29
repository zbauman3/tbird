import BarControls
import SwiftUI
import VoiceCommands

/// Shows what voice is doing, below the document. It is there while voice is listening, and after it failed.
public struct VoiceBar: View {
    let voice: VoiceSession

    public init(voice: VoiceSession) { self.voice = voice }

    public var body: some View {
        HStack(spacing: 10) {
            Label(voice.isPaused ? "Paused" : voice.mode.title, systemImage: voice.isPaused ? "pause.circle.fill" : voice.mode.symbol)
                .fontWeight(.semibold)
                .foregroundStyle(voice.isPaused ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
            Divider().frame(height: 16)
            if let feedback = voice.feedback {
                Label(feedback.message, systemImage: feedback.symbol)
                    .foregroundStyle(feedback.kind == .refused || feedback.kind == .notUnderstood ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                    .lineLimit(2)
                    .help(feedback.message)
            } else {
                Text("Listening").foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if voice.hasFailed {
                Button("Dismiss") { voice.dismissFailure() }.controlSize(.small)
            } else if voice.isPaused {
                Button("Resume") { voice.resume() }.controlSize(.small)
            } else if let words = voice.unfinishedWords {
                Text(words + "…")
                    .foregroundStyle(.secondary)
                    .italic()
                    .lineLimit(1)
                    .truncationMode(.head)
            } else if let phrase = voice.lastPhrase {
                Text("“\(phrase)”")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: voice.hasFailed || voice.isPaused ? .contain : .combine)
        .onChange(of: voice.log.last?.id) {
            guard let message = voice.feedback?.message else { return }
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

/// Turns the microphone on and off, pauses it, and switches between dictation and commands. For a bar of controls, and
/// as big as the others there. `others` are controls for something else that belong in the same group.
public struct VoiceControls<Others: View>: View {
    @Bindable var voice: VoiceSession
    let toggleMicrophone: () -> Void
    let others: Others

    public init(voice: VoiceSession, toggleMicrophone: @escaping () -> Void, @ViewBuilder others: () -> Others = EmptyView.init) {
        self.voice = voice
        self.toggleMicrophone = toggleMicrophone
        self.others = others()
    }

    public var body: some View {
        BarGroup {
            Button(action: toggleMicrophone) {
                Image(systemName: voice.isMicrophoneOn ? "mic.fill" : "mic")
                    .foregroundStyle(voice.isMicrophoneOn ? AnyShapeStyle(voice.isPaused ? .orange : .red) : AnyShapeStyle(.primary))
            }
            .buttonStyle(BarButtonStyle(minWidth: 36))
            .help(voice.isMicrophoneOn ? "Stop listening" : "Start listening")
            .accessibilityLabel(voice.isMicrophoneOn ? "Stop Listening" : "Start Listening")
            // "Pause listening" changes this, too.
            Toggle(isOn: Binding { voice.isMicrophoneOn && voice.isPaused } set: { $0 ? voice.pause() : voice.resume() }) {
                Image(systemName: "pause.fill")
                    .foregroundStyle(voice.isMicrophoneOn && voice.isPaused ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                    .accessibilityLabel("Pause Listening")
            }
            .toggleStyle(BarToggleStyle())
            .help(voice.isPaused ? "Resume listening" : "Pause listening")
            .disabled(!voice.isMicrophoneOn)
            BarSwitch("Voice mode", selection: $voice.mode, choice(.dictation), choice(.command))
            others
        }
        .fixedSize()
    }

    private func choice(_ mode: VoiceMode) -> BarSwitch<VoiceMode>.Choice { .init(mode, title: mode.title, symbol: mode.symbol) }
}

/// Switches between dictation and commands.
public struct VoiceModePicker: View {
    @Bindable var voice: VoiceSession

    public init(voice: VoiceSession) { self.voice = voice }

    public var body: some View {
        Picker("Voice mode", selection: $voice.mode) {
            ForEach(VoiceMode.allCases, id: \.self) { mode in
                Image(systemName: mode.symbol).accessibilityLabel(mode.title).help(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

extension VoiceMode {
    var title: String {
        switch self {
        case .dictation: "Dictation"
        case .command: "Commands"
        }
    }

    var symbol: String {
        switch self {
        case .dictation: "pencil.line"
        case .command: "wand.and.sparkles"
        }
    }
}

extension VoiceSession.Feedback {
    var symbol: String {
        switch kind {
        case .done: "checkmark.circle"
        case .refused: "exclamationmark.circle"
        case .notUnderstood: "questionmark.circle"
        case .question: "questionmark.bubble"
        case .info: "info.circle"
        }
    }
}
