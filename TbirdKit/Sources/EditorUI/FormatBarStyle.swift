import SwiftUI

// How the buttons, toggles, and menus of the format bar look. Change it here for all of them at once.

struct BarButtonStyle: ButtonStyle {
    var minWidth: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(BarControlLook(isOn: false, isPressed: configuration.isPressed, minWidth: minWidth))
    }
}

/// Stays marked while it is on.
struct BarToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(Look(isOn: configuration.isOn))
            .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    private struct Look: ButtonStyle {
        let isOn: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label.modifier(BarControlLook(isOn: isOn, isPressed: configuration.isPressed))
        }
    }
}

private struct BarControlLook: ViewModifier {
    let isOn: Bool, isPressed: Bool
    var minWidth: CGFloat = 28
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorSchemeContrast) private var contrast

    private var fill: Double {
        guard isEnabled else { return 0 }
        return isPressed ? 0.22 : isOn ? 0.16 : isHovered ? 0.08 : 0
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        content
            .font(.system(size: 14))
            .padding(.horizontal, 5)
            .frame(minWidth: minWidth, minHeight: 24)
            .background(.primary.opacity(fill), in: shape)
            .overlay { if isOn, contrast == .increased { shape.strokeBorder(.primary) } }
            .opacity(!isEnabled ? 0.35 : appearsActive ? 1 : 0.6)
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}
