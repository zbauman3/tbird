import AppKit
import EditorCore
import SwiftUI

/// The content of a document window: the outline beside the editor.
public final class DocumentViewController: NSSplitViewController {
    public let editor: EditorViewController
    private let content: NSSplitViewItem
    let note: DocumentNote
    private var bottomBars: [(bar: NSSplitViewItemAccessoryViewController, isNeeded: @MainActor () -> Bool)] = []

    public init(session: EditorSession, clipboardFormats: [DocumentConverter] = []) {
        editor = EditorViewController(session: session, clipboardFormats: clipboardFormats)
        content = NSSplitViewItem(viewController: editor)
        note = DocumentNote(editor: editor)
        super.init(nibName: nil, bundle: nil)
        let model = OutlineModel(session: session) { [weak editor] in editor?.focusText() }
        let outline = NSHostingController(rootView: OutlineView(model: model))
        // The outline fills the space it gets. Otherwise its content would set the window's height.
        outline.sizingOptions = []
        let sidebar = NSSplitViewItem(sidebarWithViewController: outline)
        sidebar.minimumThickness = 160
        sidebar.maximumThickness = 360
        sidebar.isCollapsed = true
        addSplitViewItem(sidebar)
        let formatBar = FormatBar(editor: editor)
        content.addTopAlignedAccessoryViewController(formatBar)
        content.addTopAlignedAccessoryViewController(NoteBarController(note: note))
        // Narrow enough for small windows, but never so narrow that it cuts off the format bar.
        content.minimumThickness = max(320, formatBar.view.fittingSize.width)
        addSplitViewItem(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Adds a bar below the text, for features that the editor does not know. It is there while
    /// `isNeeded` is true, which must only depend on observable values.
    public func addBottomBar(_ bar: NSSplitViewItemAccessoryViewController, while isNeeded: @escaping @MainActor () -> Bool) {
        bottomBars.append((bar, isNeeded))
        showBottomBars()
    }

    private func showBottomBars() {
        withObservationTracking {
            for (bar, isNeeded) in bottomBars {
                let isNeeded = isNeeded()
                if content.bottomAlignedAccessoryViewControllers.contains(bar) {
                    bar.isHidden = !isNeeded
                } else if isNeeded {
                    // Not before, because the system puts nothing behind a bar that was hidden when it was added.
                    // The text would show through it.
                    content.addBottomAlignedAccessoryViewController(bar)
                }
            }
        } onChange: { [weak self] in
            // This runs just before the change.
            Task { @MainActor in self?.showBottomBars() }
        }
    }

    /// Tells the user about a change that they did not make, with ways to see it and to undo it.
    /// `range` is where it is. Call this right after the change.
    public func showNote(_ message: String, about range: Range<Int>) { note.show(message, about: range) }

    /// Lets menus and the toolbar reach the editor while the outline has the keyboard.
    public override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        editor.responds(to: action) ? editor : super.supplementalTarget(forAction: action, sender: sender)
    }
}

@MainActor @Observable
final class OutlineModel {
    private(set) var items: [OutlineItem] = []
    /// The heading that the cursor is under.
    private(set) var current: Int?
    @ObservationIgnored private let session: EditorSession
    @ObservationIgnored private let didChoose: () -> Void

    init(session: EditorSession, didChoose: @escaping () -> Void) {
        self.session = session
        self.didChoose = didChoose
        update(.contentChanged)
        session.observe { [weak self] in self?.update($0) }
    }

    private func update(_ event: EditorSession.Event) {
        if case .contentChanged = event {
            let new = session.document.outline
            if new != items { items = new }
        }
        let index = items.lastIndex { $0.position <= session.selection.lowerBound }
        if index != current { current = index }
    }

    /// Moves the cursor to a heading. The keyboard stays in the outline, so the arrow keys work.
    func choose(_ index: Int?) {
        guard let index, items.indices.contains(index), index != current else { return }
        session.perform(.select(items[index].position..<items[index].position))
    }

    /// Moves the keyboard to the text.
    func finish() { didChoose() }
}

struct OutlineView: View {
    let model: OutlineModel

    var body: some View {
        if model.items.isEmpty {
            ContentUnavailableView("No Headings", systemImage: "list.bullet.indent", description: Text("Headings in the document appear here."))
        } else {
            List(selection: Binding { model.current } set: { model.choose($0) }) {
                ForEach(Array(model.items.enumerated()), id: \.offset) { _, item in
                    Text(item.title)
                        .lineLimit(2)
                        .padding(.leading, CGFloat(item.level - 1) * 12)
                        .accessibilityLabel("\(item.title), level \(item.level)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        .simultaneousGesture(TapGesture().onEnded { model.finish() })
                }
            }
            .onKeyPress(.return) {
                model.finish()
                return .handled
            }
            .listStyle(.sidebar)
        }
    }
}
