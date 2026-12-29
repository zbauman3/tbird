import AppKit
import EditorCore
@testable import EditorUI

/// Words that look like text typed at the cursor. `nil` takes them away.
extension EditorViewController {
    func showSpeech(_ text: String?, replacing replaced: Int = 0) { showSpeech(text.map { [Run($0, session.directFormat)] } ?? [], replacing: replaced) }
}

extension EditorTextView {
    func showSpeech(_ text: String?, replacing replaced: Int = 0) { showSpeech(text.map { [($0, typingAttributes)] } ?? [], replacing: replaced) }
}
