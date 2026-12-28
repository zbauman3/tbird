import SwiftUI

// The system's own pickers only come in a few fixed heights, so they cannot follow `BarScale`.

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

/// Shows a few choices next to each other, as pictures.
public struct BarSegments<Value: Hashable>: View {
    public struct Choice {
        let value: Value, title: String, symbol: String

        public init(_ value: Value, title: String, symbol: String) {
            self.value = value
            self.title = title
            self.symbol = symbol
        }
    }

    let label: String
    @Binding var selection: Value
    let choices: [Choice]
    @Environment(\.barScale) private var scale

    public init(_ label: String, selection: Binding<Value>, choices: [Choice]) {
        self.label = label
        _selection = selection
        self.choices = choices
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { choice in
                let isOn = choice.value == selection
                Button { selection = choice.value } label: {
                    Image(systemName: choice.symbol)
                        .font(.system(size: scale(13)))
                        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .frame(width: scale(26), height: scale.height)
                        .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: scale.shape)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(choice.title)
            }
        }
        .background(.primary.opacity(barFill), in: scale.shape)
        // To VoiceOver, it is the system's control.
        .accessibilityRepresentation {
            Picker(label, selection: $selection) {
                ForEach(choices, id: \.value) { Image(systemName: $0.symbol).accessibilityLabel($0.title).tag($0.value) }
            }
            .pickerStyle(.segmented)
        }
    }
}
