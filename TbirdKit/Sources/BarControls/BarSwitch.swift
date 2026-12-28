import SwiftUI

/// One button that goes back and forth between two choices, and shows both.
///
/// It looks like a switch, and not like two buttons: a knob lies on the choice that is on, and the other one is
/// where it goes. A click anywhere does the same, so the target is as big as the whole control.
public struct BarSwitch<Value: Hashable>: View {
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
    let first: Choice, second: Choice
    @Environment(\.barScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ label: String, selection: Binding<Value>, _ first: Choice, _ second: Choice) {
        self.label = label
        _selection = selection
        self.first = first
        self.second = second
    }

    private var isSecond: Bool { selection == second.value }
    private var current: Choice { isSecond ? second : first }
    private var other: Choice { isSecond ? first : second }

    public var body: some View {
        Button { selection = other.value } label: {
            HStack(spacing: 0) {
                picture(first)
                picture(second)
            }
            .background(alignment: isSecond ? .trailing : .leading) {
                Capsule().fill(.tint).frame(width: slot.width, height: slot.height)
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isSecond)
        }
        .buttonStyle(BarSwitchLook())
        .help("\(current.title). Click to switch to \(other.title).")
        .accessibilityLabel(label)
        .accessibilityValue(current.title)
        .accessibilityHint("Switches to \(other.title)")
    }

    private var slot: CGSize { CGSize(width: scale(25), height: scale(18)) }

    private func picture(_ choice: Choice) -> some View {
        Image(systemName: choice.symbol)
            .font(.system(size: scale(12), weight: choice.value == current.value ? .semibold : .regular))
            .foregroundStyle(choice.value == current.value ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: slot.width, height: slot.height)
    }
}

/// The track that the knob slides in.
private struct BarSwitchLook: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Track(configuration: configuration) }

    private struct Track: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false
        @Environment(\.barScale) private var scale
        @Environment(\.colorSchemeContrast) private var contrast

        var body: some View {
            configuration.label
                .padding(scale(1))
                .background(.primary.opacity(configuration.isPressed ? 0.3 : isHovered ? 0.2 : 0.13), in: .capsule)
                .overlay { if contrast == .increased { Capsule().strokeBorder(.primary) } }
                .padding(.horizontal, scale(3))
                .frame(height: scale.height)
                .contentShape(.rect)
                .onHover { isHovered = $0 }
        }
    }
}
