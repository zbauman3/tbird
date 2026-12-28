import SwiftUI

/// A text field with a list of choices. SwiftUI has none that completes what is typed, so this is the one of AppKit.
struct ComboBox: NSViewRepresentable {
    let label: String
    let value: String
    let choices: [String]
    /// Called with what was typed or picked. Returns what the box should show afterwards.
    let choose: (String) -> String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSComboBox {
        let box = NSComboBox()
        box.completes = true
        box.numberOfVisibleItems = 16
        box.addItems(withObjectValues: choices)
        box.stringValue = value
        box.setAccessibilityLabel(label)
        box.toolTip = label
        box.target = context.coordinator
        box.action = #selector(Coordinator.choose(_:))
        return box
    }

    func updateNSView(_ box: NSComboBox, context: Context) {
        context.coordinator.parent = self
        // Not while someone is typing into it.
        if box.currentEditor() == nil, box.stringValue != value { box.stringValue = value }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView box: NSComboBox, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? box.intrinsicContentSize.width, height: box.intrinsicContentSize.height)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: ComboBox?

        @objc func choose(_ box: NSComboBox) {
            // SwiftUI only updates the box if the value changed, which it does not after a mistake.
            guard let shown = parent?.choose(box.stringValue), box.currentEditor() == nil else { return }
            box.stringValue = shown
        }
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
