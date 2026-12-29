import SwiftUI

/// The list of the user's keys, to add, change, and remove them. For a page of a Settings window.
public struct KeyMapSettings: View {
    let map: KeyMap, actions: [KeyAction]
    @State private var recorder = KeyRecorder()
    @State private var selection: Set<KeyMapping.ID> = []
    @State private var problem: String?

    /// Actions that belong in the same menu have to be next to each other.
    public init(map: KeyMap, actions: [KeyAction]) {
        self.map = map
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("In shortcut mode, keys do not type. They run the actions you choose here, or do nothing. Turn it on with the keyboard button above your document, or with Edit > Shortcut Mode.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                list
                Divider()
                buttons
            }
            .background(.background)
            .clipShape(.rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }
            // Always there, so that nothing moves when a message comes.
            Text(problem ?? " ").foregroundStyle(.orange)
        }
        .padding(20)
        .frame(width: 580)
        .onDisappear { recorder.stop() }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            List(map.mappings, selection: $selection) { mapping in
                KeyMappingRow(
                    mapping: mapping, actions: actions, isRecording: recorder.target == mapping.id,
                    record: { record(mapping.id) }, choose: { map.set($0, for: mapping.id) }
                )
            }
            .onDeleteCommand(perform: remove)
            .overlay {
                if map.mappings.isEmpty { Text("Click + to add a shortcut.").foregroundStyle(.secondary) }
            }
            .onChange(of: map.mappings.count) { if let last = map.mappings.last { scroll.scrollTo(last.id) } }
        }
        .frame(height: 260)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            Button(action: add) { Image(systemName: "plus").frame(width: 28, height: 24).contentShape(.rect) }
                .help("Add a shortcut")
                .accessibilityLabel("Add Shortcut")
            Divider().frame(height: 16)
            Button(action: remove) { Image(systemName: "minus").frame(width: 28, height: 24).contentShape(.rect) }
                .disabled(selection.isEmpty)
                .help("Remove the selected shortcuts")
                .accessibilityLabel("Remove Shortcut")
            Spacer()
        }
        .buttonStyle(.borderless)
    }

    private func add() {
        // One that was never filled in is as good as a new one.
        let id = map.mappings.first { $0.press == nil && $0.action == nil }?.id ?? map.add()
        selection = [id]
        record(id)
    }

    private func remove() {
        recorder.stop()
        problem = nil
        map.remove(selection)
        selection = []
    }

    private func record(_ id: KeyMapping.ID) {
        problem = nil
        recorder.start(for: id) { press in
            guard let other = map.set(press, for: id) else { return }
            NSSound.beep()
            let title = actions.first { $0.id == other.action }?.title
            problem = "\(press.symbols) is already used" + (title.map { " for \($0)." } ?? ".")
        }
    }
}

private struct KeyMappingRow: View {
    let mapping: KeyMapping, actions: [KeyAction], isRecording: Bool
    let record: () -> Void, choose: (String) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: record) {
                Text(isRecording ? "Press keys…" : mapping.press?.symbols ?? "Set Keys")
                    .foregroundStyle(isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .lineLimit(1)
            }
            .buttonSizing(.flexible)
            .frame(width: 120)
            .help("Click, and then press the keys you want")
            .accessibilityLabel("Keys")
            .accessibilityValue(isRecording ? "Press keys" : mapping.press?.name ?? "None")
            Menu(actionTitle) { KeyActionMenu(actions: actions[...], depth: 0, choose: choose) }
                .buttonSizing(.flexible)
                .frame(width: 230)
                .accessibilityLabel("Action")
                .accessibilityValue(actionTitle)
            if let replaced = mapping.press.flatMap({ NSApp.mainMenu?.item(for: $0) }) {
                let title = replaced.title.trimmingCharacters(in: ["…"])
                Text("Replaces \(title)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("In shortcut mode, these keys do this instead of \(title).")
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private var actionTitle: String {
        guard let id = mapping.action else { return "Choose Action" }
        return actions.first { $0.id == id }?.title ?? "Unknown Action"
    }
}

/// Puts actions into the menus that their paths name.
private struct KeyActionMenu: View {
    let actions: ArraySlice<KeyAction>, depth: Int, choose: (String) -> Void

    var body: some View {
        ForEach(KeyActionPart.parts(of: actions, depth: depth)) { part in
            if let action = part.action {
                Button(part.title) { choose(action.id) }
            } else {
                Menu(part.title) { KeyActionMenu(actions: part.actions, depth: depth + 1, choose: choose) }
            }
        }
    }
}

/// One line of such a menu: an action, or a menu with more.
struct KeyActionPart: Identifiable {
    let title: String
    let actions: ArraySlice<KeyAction>
    let action: KeyAction?
    var id: Int { actions.startIndex }

    static func parts(of actions: ArraySlice<KeyAction>, depth: Int) -> [KeyActionPart] {
        var parts: [KeyActionPart] = [], rest = actions
        while let first = rest.first {
            let title = first.path[depth]
            guard first.path.count > depth + 1 else {
                parts.append(KeyActionPart(title: title, actions: rest.prefix(1), action: first))
                rest = rest.dropFirst()
                continue
            }
            let same = rest.prefix { $0.path.count > depth + 1 && $0.path[depth] == title }
            parts.append(KeyActionPart(title: title, actions: same, action: nil))
            rest = rest[same.endIndex...]
        }
        return parts
    }
}
