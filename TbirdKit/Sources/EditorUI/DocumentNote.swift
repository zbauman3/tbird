import AppKit
import EditorCore
import SwiftUI

/// Tells the user about a change that they did not make. It stays until they close it, or for a few
/// seconds after they go on writing.
@MainActor @Observable
final class DocumentNote {
    private(set) var message: String?
    /// Only while the change is still the last one. After that, undoing would take back something else.
    private(set) var canUndo = false
    @ObservationIgnored private var range = 0..<0
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private weak var editor: EditorViewController?
    /// How long the note stays after the user goes on writing.
    @ObservationIgnored var delay = Duration.seconds(5)

    init(editor: EditorViewController) {
        self.editor = editor
        editor.session.observe { [weak self] event in
            if case .contentChanged = event { self?.documentDidChange() }
        }
    }

    func show(_ message: String, about range: Range<Int>) {
        hiding?.cancel()
        hiding = nil
        self.message = message
        self.range = range
        canUndo = true
        AccessibilityNotification.Announcement(message).post()
    }

    func reveal() { editor?.reveal(range) }

    func undo() {
        guard canUndo else { return }
        editor?.session.perform(.undo)
        hide()
    }

    func hide() {
        hiding?.cancel()
        hiding = nil
        message = nil
        canUndo = false
    }

    private func documentDidChange() {
        guard message != nil, hiding == nil else { return }
        canUndo = false
        hiding = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.hide() }
        }
    }
}

struct NoteBar: View {
    let note: DocumentNote

    var body: some View {
        HStack(spacing: 10) {
            Label(note.message ?? "", systemImage: "sparkles").lineLimit(2)
            Spacer(minLength: 12)
            Button("Show") { note.reveal() }
            if note.canUndo { Button("Undo") { note.undo() } }
            Button("Close", systemImage: "xmark") { note.hide() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Close")
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

final class NoteBarController: NSSplitViewItemAccessoryViewController {
    private let note: DocumentNote

    init(note: DocumentNote) {
        self.note = note
        super.init(nibName: nil, bundle: nil)
        isHidden = true
        followNote()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let host = NSHostingView(rootView: NoteBar(note: note))
        // Long messages must not make the window wider.
        host.sizingOptions = .minSize
        host.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view = host
    }

    private func followNote() {
        withObservationTracking {
            isHidden = note.message == nil
        } onChange: { [weak self] in
            // This runs just before the change.
            Task { @MainActor in self?.followNote() }
        }
    }
}
