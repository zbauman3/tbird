import EditorCore
import SwiftUI
import Testing
import VoiceCommands
@testable import VoiceUI

/// Whatever voice does, the controls beside these must not move.
@MainActor
@Test func voiceControlsKeepTheirSize() {
    let voice = VoiceSession(editor: EditorSession(), source: { AsyncThrowingStream { _ in } }, microphone: { AsyncThrowingStream { _ in } })
    func size() -> CGSize { NSHostingController(rootView: VoiceControls(voice: voice) {}).sizeThatFits(in: CGSize(width: 1000, height: 1000)) }
    let before = size()
    #expect(before.width > 0 && before.height == 24)
    voice.startListening(withMicrophone: true)
    #expect(voice.isMicrophoneOn && size() == before)
    voice.pause()
    #expect(voice.isPaused && size() == before)
    voice.mode = .command
    #expect(size() == before)
    voice.stopListening()
    #expect(size() == before)
}
