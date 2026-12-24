import AppKit
import SwiftUI
import VoiceCommands

/// The voice controls of a document window, as AppKit parts for the app to place.
@MainActor
public enum VoiceViews {
    public static let modeItemIdentifier = NSToolbarItem.Identifier("voice-mode")

    public static func modeItem(for voice: VoiceSession) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: modeItemIdentifier)
        item.view = NSHostingView(rootView: VoiceModePicker(voice: voice))
        item.label = "Voice Mode"
        item.toolTip = "Switch between writing and commands"
        return item
    }

    public static func bar(for voice: VoiceSession) -> NSSplitViewItemAccessoryViewController {
        VoiceBarController(voice: voice)
    }
}

private final class VoiceBarController: NSSplitViewItemAccessoryViewController {
    private let voice: VoiceSession

    init(voice: VoiceSession) {
        self.voice = voice
        super.init(nibName: nil, bundle: nil)
        isHidden = true
        followListening()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let host = NSHostingView(rootView: VoiceBar(voice: voice))
        // Long messages must not make the window wider.
        host.sizingOptions = .minSize
        host.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view = host
    }

    private func followListening() {
        withObservationTracking {
            isHidden = !voice.isListening
        } onChange: { [weak self] in
            // This runs just before the change.
            Task { @MainActor in self?.followListening() }
        }
    }
}
