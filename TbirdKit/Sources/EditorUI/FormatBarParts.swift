import SwiftUI

/// A text field with a button that opens a menu of choices. Both look like one control.
///
/// Return uses what was typed. Escape, or going elsewhere, brings the old value back.
struct ChoiceField: View {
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
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 0) {
            TextField(label, text: $text)
                .textFieldStyle(.plain)
                // In a title bar, the system dims the text otherwise.
                .foregroundStyle(Color(nsColor: .labelColor))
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
                .padding(.leading, 7)
                .help(label)
                .accessibilityLabel(label)
            ChoiceMenu(label: label, choices: choices, isChosen: isChosen) { text = choose($0) }
                .equatable()
        }
        .frame(height: 24)
        .background(.primary.opacity(0.06), in: shape)
        .overlay {
            shape.strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.12)), lineWidth: isFocused ? 2 : 1)
                .allowsHitTesting(false)
        }
        .opacity(appearsActive ? 1 : 0.6)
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
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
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

/// Puts views in a row, and goes on in another row when there is no more room.
struct WrappingRow: Layout {
    var spacing: CGFloat
    var rowSpacing: CGFloat

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0, height: CGFloat = 0
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width { rows.append(Row()) }
            var row = rows.removeLast()
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
            rows.append(row)
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        return CGSize(
            width: rows.map(\.width).max() ?? 0,
            height: rows.map(\.height).reduce(0, +) + rowSpacing * CGFloat(rows.count - 1)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y + row.height / 2), anchor: .leading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }
}
