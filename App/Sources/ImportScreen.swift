import AppKit
import EditorCore
import SwiftUI

/// Shows what an import cannot keep, before the document opens.
@MainActor
enum ImportScreen {
    /// Returns whether to go ahead.
    static func confirm(_ items: [LeftOutItem], fileName: String) -> Bool {
        ask(
            "Some parts of “\(fileName)” can’t be kept",
            "tbird will open a copy without them. The original file will not change.", "Open Copy", items
        )
    }

    static func confirmPaste(_ items: [LeftOutItem]) -> Bool {
        ask("Some of the copied text can’t be kept", "tbird will paste the rest.", "Paste", items)
    }

    private static func ask(_ title: String, _ explanation: String, _ action: String, _ items: [LeftOutItem]) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = explanation
        let list = NSHostingView(rootView: LeftOutList(items: items))
        list.frame.size = NSSize(width: 340, height: min(list.fittingSize.height, 260))
        alert.accessoryView = list
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

private struct LeftOutList: View {
    let items: [LeftOutItem]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(items, id: \.name) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.count > 1 ? "\(item.name) (\(item.count))" : item.name).fontWeight(.medium)
                        if let note = item.note { Text(note).font(.callout).foregroundStyle(.secondary) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.leading, 6)
            .frame(width: 340, alignment: .leading)
        }
    }
}
