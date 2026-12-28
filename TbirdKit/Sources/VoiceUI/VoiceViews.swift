import AppKit
import SwiftUI
import VoiceCommands

/// The voice status bar of a document window, as an AppKit part for the app to place. `VoiceControls` is a SwiftUI view.
@MainActor
public enum VoiceViews {
    public static func bar(for voice: VoiceSession) -> NSSplitViewItemAccessoryViewController {
        VoiceBarController(voice: voice)
    }

    /// Whether the bar has something to show. This is observable.
    public static func needsBar(_ voice: VoiceSession) -> Bool { voice.isListening || voice.hasFailed }
}

private final class VoiceBarController: NSSplitViewItemAccessoryViewController {
    private let voice: VoiceSession

    init(voice: VoiceSession) {
        self.voice = voice
        super.init(nibName: nil, bundle: nil)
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
}
