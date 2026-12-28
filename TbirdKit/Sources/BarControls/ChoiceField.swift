import SwiftUI

/// A text field with a button that opens a menu of choices. Both look like one control.
///
/// Return uses what was typed. Escape, or going elsewhere, brings the old value back.
public struct ChoiceField: View {
    let label: String
    let value: String
    let choices: [String]
    /// Which choice gets a checkmark. The menu asks when it opens.
    let isChosen: (String) -> Bool
    /// Called with what was typed or picked. Returns what the field should show afterwards.
    let choose: (String) -> String
    /// Leaves the field without a change.
    let cancel: () -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.barScale) private var scale

    public init(
        label: String, value: String, choices: [String], isChosen: @escaping (String) -> Bool,
        choose: @escaping (String) -> String, cancel: @escaping () -> Void
    ) {
        self.label = label
        self.value = value
        self.choices = choices
        self.isChosen = isChosen
        self.choose = choose
        self.cancel = cancel
    }

    public var body: some View {
        HStack(spacing: 0) {
            TextField(label, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: scale(13)))
                // In a title bar, the system dims the text otherwise. It also does that to `labelColor` while the
                // window is not active, on top of what `FormatBar` does.
                .foregroundStyle(.primary)
                .labelsHidden()
                .focused($isFocused)
                // The field writes what was typed into `text` once more when it ends, so that has to happen first.
                .onSubmit { Task { text = choose(text) } }
                .onKeyPress(.escape) {
                    Task {
                        cancel()
                        text = value
                    }
                    return .handled
                }
                .padding(.leading, scale(7))
                .help(label)
                .accessibilityLabel(label)
            ChoiceMenu(label: label, choices: choices, isChosen: isChosen) { text = choose($0) }
                .equatable()
        }
        .frame(height: scale.height)
        .background(.primary.opacity(0.06), in: scale.shape)
        .overlay {
            scale.shape.strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.12)), lineWidth: isFocused ? 2 : 1)
                .allowsHitTesting(false)
        }
        .onChange(of: value, initial: true) { if !isFocused { text = value } }
        .onChange(of: isFocused) { if !isFocused { text = value } }
    }
}

/// The closures always do the same, so only the list matters for whether this changed. Otherwise SwiftUI
/// would go through all fonts each time the cursor gets to text in another one.
private struct ChoiceMenu: View, @MainActor Equatable {
    let label: String
    let choices: [String]
    let isChosen: (String) -> Bool
    let choose: (String) -> Void

    static func == (one: Self, other: Self) -> Bool { one.label == other.label && one.choices == other.choices }

    var body: some View {
        Menu {
            ForEach(choices, id: \.self) { choice in
                ChoiceItem(title: choice, isChosen: isChosen, choose: choose)
            }
        } label: {
            BarMenuArrow()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(BarButtonStyle(minWidth: 22))
        .fixedSize()
        .help("\(label) Choices")
        .accessibilityLabel("\(label) Choices")
    }
}

private struct ChoiceItem: View {
    let title: String
    let isChosen: (String) -> Bool
    let choose: (String) -> Void

    var body: some View {
        Toggle(title, isOn: Binding { isChosen(title) } set: { _ in choose(title) })
    }
}
