import SwiftUI

// How the controls of a bar look. Change it here for all of them at once.

public struct BarButtonStyle: ButtonStyle {
    let minWidth: CGFloat, isFilled: Bool

    /// `minWidth` is for the regular size. A filled button has a background even when nothing happens to it.
    public init(minWidth: CGFloat = 28, isFilled: Bool = false) {
        self.minWidth = minWidth
        self.isFilled = isFilled
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(BarControlLook(isOn: false, isPressed: configuration.isPressed, minWidth: minWidth, isFilled: isFilled))
    }
}

/// Stays marked while it is on.
public struct BarToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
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

/// The background of groups, and of controls that always have one.
let barFill = 0.1

/// Buttons that belong together, in a row on one shaded background. Leave the shading out for controls that have a
/// background of their own.
public struct BarGroup<Content: View>: View {
    let spacing: CGFloat, isShaded: Bool
    @ViewBuilder let content: Content
    @Environment(\.barScale) private var scale
    @Environment(\.colorSchemeContrast) private var contrast

    /// `spacing` is for the regular size.
    public init(spacing: CGFloat = 1, isShaded: Bool = true, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.isShaded = isShaded
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: scale(spacing)) { content }
            .background(.primary.opacity(isShaded ? barFill : 0), in: scale.shape)
            .overlay { if isShaded, contrast == .increased { scale.shape.strokeBorder(.primary.opacity(0.5)).allowsHitTesting(false) } }
    }
}

extension BarScale {
    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: self(6), style: .continuous) }
}

private struct BarControlLook: ViewModifier {
    let isOn: Bool, isPressed: Bool
    var minWidth: CGFloat = 28
    var isFilled = false
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.barScale) private var scale

    private var fill: Double {
        let rest = isFilled ? barFill : 0
        guard isEnabled else { return rest }
        // These have to stand out from the shading of a `BarGroup`, too.
        return isPressed ? 0.3 : isOn ? 0.22 : isHovered ? rest + 0.08 : rest
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: scale(14)))
            .padding(.horizontal, scale(5))
            .frame(minWidth: scale(minWidth), minHeight: scale.height)
            .background(.primary.opacity(fill), in: scale.shape)
            .overlay { if isOn, contrast == .increased { scale.shape.strokeBorder(.primary) } }
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(scale.shape)
            .onHover { isHovered = $0 }
    }
}

/// The small arrow of a control that opens a menu. Next to something else in the same button, hide it from
/// accessibility, because VoiceOver finds the button twice otherwise, once for each picture.
public struct BarMenuArrow: View {
    var symbol: String
    @Environment(\.barScale) private var scale

    public init() { symbol = "chevron.down" }
    init(symbol: String) { self.symbol = symbol }

    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: scale(9), weight: .semibold))
    }
}
