import SwiftUI

// The system's own pop-up buttons only come in a few fixed heights, so they cannot follow `BarScale`.

/// Shows one of several choices, and all of them in a menu.
public struct BarPicker<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let choices: [Value]
    let title: (Value) -> String
    @Environment(\.barScale) private var scale

    public init(_ label: String, selection: Binding<Value>, choices: [Value], title: @escaping (Value) -> String) {
        self.label = label
        _selection = selection
        self.choices = choices
        self.title = title
    }

    public var body: some View {
        Menu {
            // A picker in here would add dividers around the choices.
            ForEach(choices, id: \.self) { choice in
                Toggle(title(choice), isOn: Binding { choice == selection } set: { _ in selection = choice })
            }
        } label: {
            HStack(spacing: scale(4)) {
                Text(title(selection)).font(.system(size: scale(13))).lineLimit(1)
                Spacer(minLength: 0)
                BarMenuArrow(symbol: "chevron.up.chevron.down").accessibilityHidden(true)
            }
            .padding(.horizontal, scale(3))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(BarButtonStyle(isFilled: true))
        .accessibilityLabel(label)
        .accessibilityValue(title(selection))
    }
}
