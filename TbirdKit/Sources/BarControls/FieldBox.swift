import SwiftUI

/// A text field with other controls beside it. All of it looks like one control.
///
/// Return uses what was typed. Escape, or going elsewhere, brings the old value back.
struct FieldBox<Leading: View, Trailing: View>: View {
    let label: String
    let value: String
    var alignment = TextAlignment.leading
    /// Called with what was typed. Returns what the field should show afterwards.
    let choose: (String) -> String
    /// Leaves the field without a change.
    let cancel: () -> Void
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.barScale) private var scale

    var body: some View {
        HStack(spacing: 0) {
            leading
            TextField(label, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: scale(13)))
                .multilineTextAlignment(alignment)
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
                .padding(.leading, alignment == .leading ? scale(7) : 0)
                .help(label)
                .accessibilityLabel(label)
            trailing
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
