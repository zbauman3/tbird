import SwiftUI

/// The picture of a control that sets a color: what gets the color, and a bar below it that shows which one.
public struct BarColorPicture: View {
    public enum Subject: Sendable { case text, highlight }

    let subject: Subject, color: Color?
    @Environment(\.barScale) private var scale

    /// Without a color, the bar is only an outline.
    public init(_ subject: Subject, color: Color?) {
        self.subject = subject
        self.color = color
    }

    public var body: some View {
        VStack(spacing: scale(1)) {
            picture.frame(height: scale(12), alignment: subject == .text ? .center : .top)
            RoundedRectangle(cornerRadius: scale(1))
                .fill(color ?? .clear)
                // Shows where the bar is, if it has the color of what is behind it.
                .overlay { RoundedRectangle(cornerRadius: scale(1)).strokeBorder(.primary.opacity(color == nil ? 0.6 : 0.25), lineWidth: color == nil ? 1 : 0.5) }
                .frame(width: scale(15), height: scale(4))
        }
    }

    @ViewBuilder private var picture: some View {
        switch subject {
        case .text: Text(verbatim: "A").font(.system(size: scale(13), weight: .medium))
        case .highlight:
            // The second layer is a thin line, where the bar goes.
            Image(systemName: "highlighter")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.primary, .clear)
                .font(.system(size: scale(13)))
                .offset(y: scale(-1))
        }
    }
}
