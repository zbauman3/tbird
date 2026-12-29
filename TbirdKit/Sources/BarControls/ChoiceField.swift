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
        FieldBox(label: label, value: value, choose: choose, cancel: cancel) {
        } trailing: {
            ChoiceMenu(label: label, choices: choices, isChosen: isChosen) { _ = choose($0) }
                .equatable()
        }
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
