import AppKit
import SwiftUI
import VoiceCommands

/// The voice controls of a document window, as AppKit parts for the app to place.
@MainActor
public enum VoiceViews {
    public static let modeItemIdentifier = NSToolbarItem.Identifier("voice-mode")

    /// The microphone button and the mode switch. They share one toolbar item, so that the button also
    /// shows up in toolbars that were customized before it existed.
    public static func modeItem(for voice: VoiceSession, toggleMicrophone: @escaping () -> Void) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: modeItemIdentifier)
        item.view = NSHostingView(rootView: VoiceControls(voice: voice, toggleMicrophone: toggleMicrophone))
        item.label = "Voice"
        return item
    }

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
