import SwiftUI

/// The usual picture for the color of text: a letter, and a bar below it in that color.
public struct BarColorLetter: View {
    let color: Color
    @Environment(\.barScale) private var scale

    public init(color: Color) { self.color = color }

    public var body: some View {
        VStack(spacing: scale(1)) {
            Text(verbatim: "A")
                .font(.system(size: scale(13), weight: .medium))
                .frame(height: scale(12))
            RoundedRectangle(cornerRadius: scale(1))
                .fill(color)
                // Shows where the bar is, if it has the color of what is behind it.
                .overlay { RoundedRectangle(cornerRadius: scale(1)).strokeBorder(.primary.opacity(0.25), lineWidth: 0.5) }
                .frame(width: scale(15), height: scale(4))
        }
    }
}
