import AppKit
import SpeechInput
import SwiftUI
import VoiceCommands

/// A developer tool that stands in for speaking. Typed phrases take the same way as spoken ones:
/// they arrive through the document's transcriber, in whatever mode and state voice is in.
@MainActor
public final class SpeechSimulator {
    /// The voice of one document, and the transcriber that feeds it.
    public struct Target {
        public let name: String
        public let voice: VoiceSession
        public let transcriber: TypedTranscriber

        public init(name: String, voice: VoiceSession, transcriber: TypedTranscriber) {
            self.name = name
            self.voice = voice
            self.transcriber = transcriber
        }
    }

    let model: Model
    private var panel: NSPanel?
    private var observers: [any NSObjectProtocol] = []

    /// `target` returns the document in front, or `nil` if there is none.
    public init(target: @escaping @MainActor () -> Target?) {
        model = Model(findTarget: target)
    }

    public func show() {
        let isNew = panel == nil
        let panel = panel ?? makePanel()
        self.panel = panel
        model.update()
        // Opening the tool is like turning on the microphone.
        model.target?.voice.startListening()
        if isNew { panel.center() }
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentViewController: NSHostingController(rootView: SpeechSimulatorView(model: model)))
        panel.styleMask = [.titled, .closable, .resizable, .utilityWindow]
        panel.title = "Simulate Speech"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.setContentSize(NSSize(width: 460, height: 420))
        panel.setFrameAutosaveName("SpeechSimulator")
        // Follow the document in front.
        for name in [NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // The closing window is still there until the next turn.
                Task { @MainActor in self?.model.update() }
            })
        }
        return panel
    }

    @MainActor @Observable
    final class Model {
        private(set) var target: Target?
        /// Words show up while they are typed, as they do while someone speaks.
        var text = "" {
            didSet { if text != oldValue, !text.isEmpty || !isSending { target?.transcriber.start(saying: text) } }
        }
        @ObservationIgnored private var isSending = false
        @ObservationIgnored private let findTarget: @MainActor () -> Target?

        init(findTarget: @escaping @MainActor () -> Target?) { self.findTarget = findTarget }

        func update() { target = findTarget() }

        func send() {
            let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !phrase.isEmpty, let target, target.voice.isListening else { return NSSound.beep() }
            target.transcriber.say(phrase)
            isSending = true
            text = ""
            isSending = false
        }

        /// The log as lines for `Tests/VoiceCommandsTests/Phrases/commands.txt`.
        var testLines: String {
            (target?.voice.log ?? []).filter { $0.mode == .command }.map(\.testLine).joined(separator: "\n")
        }
    }
}

struct SpeechSimulatorView: View {
    @Bindable var model: SpeechSimulator.Model
    @FocusState private var isTyping: Bool

    var body: some View {
        if let target = model.target {
            VStack(spacing: 0) {
                HStack {
                    Toggle("Listening", isOn: Binding { target.voice.isListening } set: {
                        if $0 { target.voice.startListening() } else { target.voice.stopListening() }
                    })
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    Spacer()
                    Text(target.name).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    VoiceModePicker(voice: target.voice)
                }
                .padding(10)
                Divider()
                log(target.voice)
                Divider()
                HStack {
                    TextField("Type what you would say, then press Return", text: $model.text)
                        .textFieldStyle(.roundedBorder)
                        .focused($isTyping)
                        .onSubmit {
                            model.send()
                            isTyping = true
                        }
                        .disabled(!target.voice.isListening)
                    Button("Copy Log") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.testLines, forType: .string)
                    }
                    .disabled(model.testLines.isEmpty)
                    .help("Copy the commands in the format of the test phrases")
                }
                .padding(10)
            }
            .frame(minWidth: 380, minHeight: 260)
            .onAppear { isTyping = true }
            .onChange(of: target.voice.isListening) { isTyping = target.voice.isListening }
        } else {
            ContentUnavailableView("No Document", systemImage: "doc", description: Text("Open a document to talk to it."))
                .frame(minWidth: 380, minHeight: 260)
        }
    }

    private func log(_ voice: VoiceSession) -> some View {
        ScrollViewReader { scroll in
            List(voice.log) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("“\(entry.phrase)”").fontWeight(.medium)
                        Spacer()
                        Image(systemName: entry.mode.symbol).foregroundStyle(.secondary).accessibilityLabel(entry.mode.title)
                    }
                    Label(entry.feedback.message, systemImage: entry.feedback.symbol).font(.callout)
                    ForEach(Array(entry.readings.enumerated()), id: \.offset) { _, reading in
                        Text("\(reading.code)   \(reading.confidence.formatted(.percent.precision(.fractionLength(0))))")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .help(reading.answers.map { "\($0.question): \($0.choice ?? "none") \($0.confidence.formatted(.percent.precision(.fractionLength(0))))" }.joined(separator: "\n"))
                    }
                }
                .textSelection(.enabled)
                .id(entry.id)
            }
            .onChange(of: voice.log.last?.id) { _, last in
                if let last { scroll.scrollTo(last, anchor: .bottom) }
            }
        }
    }
}
