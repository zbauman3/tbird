import AppKit
import EditorCore
import SwiftUI

/// What the link popover shows, and what accepting it does. Make it when the popover opens: it is about the text that
/// is selected then.
@MainActor @Observable
final class LinkDraft {
    var text: String
    var address: String { didSet { if address != chosen?.address { chosen = nil } } }
    let outline: [OutlineItem]
    /// Several paragraphs cannot be edited in one line. They can still be linked.
    let canEditText: Bool
    let isEditing: Bool
    private let original: String
    /// Two headings can have the same title, so this remembers which one was picked.
    @ObservationIgnored private var chosen: (address: String, item: OutlineItem)?

    init(_ session: EditorSession) {
        let selected = session.selectedText, link = session.selectedLink
        canEditText = !selected.contains { $0.isNewline }
        original = canEditText ? selected : selected.split(whereSeparator: \.isNewline).joined(separator: " ")
        text = original
        outline = session.document.outline.filter { !$0.title.isEmpty }
        isEditing = link != nil
        address = link ?? ""
        if let link, let position = session.document.position(ofLink: link), let item = outline.first(where: { $0.position == position }) { choose(item) }
    }

    /// Headings look like "#Plans" in the address field.
    func choose(_ item: OutlineItem) {
        chosen = ("#" + item.title, item)
        address = "#" + item.title
    }

    private var target: LinkTarget? {
        let address = address.trimmingCharacters(in: .whitespaces)
        if let chosen { return .heading(at: chosen.item.position) }
        if address.hasPrefix("#"), let item = outline.first(where: { $0.title.localizedCaseInsensitiveCompare(address.dropFirst()) == .orderedSame }) {
            return .heading(at: item.position)
        }
        // Any other link inside the document would lead nowhere.
        return address.hasPrefix("#") || LinkAddress.completed(address) == nil ? nil : .address(address)
    }

    /// `nil` while there is nowhere to go.
    var command: EditorCommand? {
        target.map { .writeLink(text == original ? nil : text, to: $0) }
    }
}

private extension String {
    func localizedCaseInsensitiveCompare(_ other: Substring) -> ComparisonResult { localizedCaseInsensitiveCompare(String(other)) }
}

/// The inside of the link popover.
struct LinkEditor: View {
    private enum Field { case text, address }

    @Bindable var draft: LinkDraft
    let accept: (EditorCommand) -> Void
    let cancel: () -> Void
    @FocusState private var focus: Field?

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Text").gridColumnAlignment(.trailing)
                    TextField("Text", text: $draft.text, prompt: Text("Same as the URL"))
                        .focused($focus, equals: .text)
                        .disabled(!draft.canEditText)
                }
                GridRow {
                    Text("URL")
                    HStack(spacing: 4) {
                        TextField("URL", text: $draft.address, prompt: Text("example.com"))
                            .focused($focus, equals: .address)
                        if !draft.outline.isEmpty { headings }
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            HStack {
                if draft.isEditing {
                    // Keeps the text of the link, whatever was typed here.
                    Button("Remove Link", role: .destructive) { accept(.writeLink(nil, to: nil)) }
                    Spacer()
                }
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button("Accept") { if let command = draft.command { accept(command) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.command == nil)
            }
        }
        .padding(14)
        .frame(width: 320)
        // Straight to what is missing.
        .onAppear { focus = draft.text.isEmpty ? .text : .address }
    }

    private var headings: some View {
        Menu {
            Section("Headings in This Document") {
                ForEach(draft.outline.indices, id: \.self) { index in
                    Button(draft.outline[index].title) { draft.choose(draft.outline[index]) }
                }
            }
        } label: {
            Image(systemName: "number")
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Link to a heading in this document")
        .accessibilityLabel("Headings in This Document")
    }
}
