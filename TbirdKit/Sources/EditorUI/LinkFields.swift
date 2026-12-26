import AppKit
import EditorCore

/// Asks for a link: an address, or a heading in the document. Filling in one empties the other, so it is
/// always clear which one counts.
@MainActor
final class LinkFields: NSObject, NSTextFieldDelegate {
    let address: NSTextField
    let heading = NSPopUpButton()
    let view: NSView
    private let outline: [OutlineItem]

    /// Starts with the link that is selected.
    init(_ session: EditorSession) {
        outline = session.document.outline
        let current = session.selectedLink
        address = NSTextField(string: current.map { $0.hasPrefix("#") ? "" : $0 } ?? "")
        address.placeholderString = "example.com or name@example.com"
        address.setAccessibilityLabel("Web or email address")
        heading.setAccessibilityLabel("Heading in this document")
        heading.addItem(withTitle: "None")
        // Built one at a time, because a popup button drops repeated titles.
        for item in outline { heading.menu?.addItem(NSMenuItem(title: item.title, action: nil, keyEquivalent: "")) }
        if let current, let position = session.document.position(ofLink: current),
           let index = outline.firstIndex(where: { $0.position == position }) { heading.selectItem(at: index + 1) }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Address:"), address], [NSTextField(labelWithString: "Or heading:"), heading],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        address.widthAnchor.constraint(equalToConstant: 260).isActive = true
        heading.widthAnchor.constraint(equalToConstant: 260).isActive = true
        grid.frame.size = grid.fittingSize
        view = grid
        super.init()
        address.delegate = self
        heading.target = self
        heading.action = #selector(chooseHeading(_:))
    }

    /// Makes the link, or `nil` if nothing was filled in.
    var command: EditorCommand? {
        if !address.stringValue.isEmpty { return .setLink(address.stringValue) }
        return heading.indexOfSelectedItem > 0 ? .linkToHeading(at: outline[heading.indexOfSelectedItem - 1].position) : nil
    }

    func controlTextDidChange(_ notification: Notification) {
        if !address.stringValue.isEmpty { heading.selectItem(at: 0) }
    }

    @objc private func chooseHeading(_ sender: Any?) {
        if heading.indexOfSelectedItem > 0 { address.stringValue = "" }
    }
}
