import AppKit
import EditorCore

/// The toolbar of a document window. It shows the format of the selection and runs commands.
@MainActor
public final class EditorToolbar: NSObject, NSToolbarDelegate, NSComboBoxDelegate {
    private static let toggles: [(TextToggle, symbol: String, label: String)] = [
        (.bold, "bold", "Bold"), (.italic, "italic", "Italic"),
        (.underline, "underline", "Underline"), (.strikethrough, "strikethrough", "Strikethrough"),
    ]
    private static let systemFontName = "System Font"
    private static let sizes = [9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32, 36, 48, 64, 72]

    public let toolbar = NSToolbar(identifier: "Editor")
    private weak var editor: EditorViewController?
    private let session: EditorSession
    private let fontBox = NSComboBox()
    private let sizeBox = NSComboBox()
    private var toggleGroup: NSToolbarItemGroup?

    public init(editor: EditorViewController) {
        self.editor = editor
        session = editor.session
        super.init()
        fontBox.addItems(withObjectValues: [Self.systemFontName] + NSFontManager.shared.availableFontFamilies)
        fontBox.setAccessibilityLabel("Font")
        sizeBox.addItems(withObjectValues: Self.sizes)
        sizeBox.setAccessibilityLabel("Font size")
        for (box, width) in [(fontBox, 150.0), (sizeBox, 60.0)] {
            box.completes = true
            box.numberOfVisibleItems = 16
            box.target = self
            box.action = #selector(changeFont(_:))
            box.delegate = self
            box.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        session.observe { [weak self] _ in self?.showFormat() }
        showFormat()
    }

    /// Updates the controls to match the selection.
    private func showFormat() {
        let format = session.visibleFormat
        if fontBox.currentEditor() == nil { fontBox.stringValue = format.fontName ?? Self.systemFontName }
        if sizeBox.currentEditor() == nil { sizeBox.stringValue = (format.fontSize ?? 14).formatted() }
        for (index, toggle) in Self.toggles.enumerated() {
            toggleGroup?.setSelected(session.isOn(toggle.0), at: index)
        }
    }

    @objc private func changeFont(_ sender: NSComboBox) {
        if sender === fontBox {
            let families = NSFontManager.shared.availableFontFamilies
            if let family = families.first(where: { $0.localizedCaseInsensitiveCompare(sender.stringValue) == .orderedSame }) {
                if family != session.visibleFormat.fontName { session.perform(.formatText(.fontName(family))) }
            } else if sender.stringValue.localizedCaseInsensitiveCompare(Self.systemFontName) == .orderedSame {
                if session.visibleFormat.fontName != nil { session.perform(.formatText(.fontName(nil))) }
            } else {
                NSSound.beep()
            }
        } else if let size = try? Double(sender.stringValue, format: .number), size > 0 {
            if size != session.visibleFormat.fontSize { session.perform(.formatText(.fontSize(size))) }
        } else {
            NSSound.beep()
        }
        editor?.focusText()
        showFormat()
    }

    @objc private func changeToggle(_ sender: NSToolbarItemGroup) {
        session.perform(.toggle(Self.toggles[sender.selectedIndex].0))
        showFormat()
    }

    // MARK: Items

    private enum Item {
        static let font = NSToolbarItem.Identifier("font")
        static let size = NSToolbarItem.Identifier("size")
        static let toggles = NSToolbarItem.Identifier("toggles")
        static let color = NSToolbarItem.Identifier("color")
        static let highlight = NSToolbarItem.Identifier("highlight")
    }

    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Item.font, Item.size, Item.toggles, Item.color, Item.highlight]
    }

    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space, .flexibleSpace]
    }

    public func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Item.font: return view(fontBox, identifier, "Font")
        case Item.size: return view(sizeBox, identifier, "Size")
        case Item.color: return menu(CommandMenus.textColor(), identifier, "character.textbox", "Text Color")
        case Item.highlight: return menu(CommandMenus.highlight(), identifier, "highlighter", "Highlight")
        case Item.toggles:
            let group = NSToolbarItemGroup(
                itemIdentifier: identifier,
                images: Self.toggles.map { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.label)! },
                selectionMode: .selectAny, labels: Self.toggles.map(\.label),
                target: self, action: #selector(changeToggle(_:))
            )
            group.label = "Style"
            for (item, toggle) in zip(group.subitems, Self.toggles) { item.toolTip = toggle.label }
            if flag {
                toggleGroup = group
                showFormat()
            }
            return group
        default: return nil
        }
    }

    private func view(_ view: NSView, _ identifier: NSToolbarItem.Identifier, _ label: String) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.view = view
        item.label = label
        item.toolTip = label
        return item
    }

    private func menu(_ menu: NSMenu, _ identifier: NSToolbarItem.Identifier, _ symbol: String, _ label: String) -> NSToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: identifier)
        item.menu = menu
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.label = label
        item.toolTip = label
        return item
    }
}
