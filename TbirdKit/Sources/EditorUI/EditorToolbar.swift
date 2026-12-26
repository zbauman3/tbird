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
    private let styleMenu = NSPopUpButton()
    private let fontBox = NSComboBox()
    private let sizeBox = NSComboBox()
    private var toggleGroup: NSToolbarItemGroup?
    private let extraItems: [(NSToolbarItem.Identifier, () -> NSToolbarItem)]

    /// The app can add items for features that the editor does not know. They come first.
    public init(editor: EditorViewController, extraItems: [(NSToolbarItem.Identifier, () -> NSToolbarItem)] = []) {
        self.editor = editor
        self.extraItems = extraItems
        session = editor.session
        super.init()
        styleMenu.menu = CommandMenus.paragraphStyles()
        styleMenu.menu?.items.forEach { $0.keyEquivalent = "" }
        styleMenu.setAccessibilityLabel("Paragraph style")
        styleMenu.widthAnchor.constraint(equalToConstant: 118).isActive = true
        fontBox.addItems(withObjectValues: [Self.systemFontName] + NSFontManager.shared.availableFontFamilies)
        fontBox.setAccessibilityLabel("Font")
        sizeBox.addItems(withObjectValues: Self.sizes)
        sizeBox.setAccessibilityLabel("Font size")
        for (box, width) in [(fontBox, 140.0), (sizeBox, 58.0)] {
            box.completes = true
            box.numberOfVisibleItems = 16
            box.target = self
            box.action = #selector(changeFont(_:))
            box.delegate = self
            box.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        // It is always there and always the same (ADR-0036).
        toolbar.allowsUserCustomization = false
        toolbar.allowsDisplayModeCustomization = false
        toolbar.autosavesConfiguration = false
        session.observe { [weak self] _ in self?.showFormat() }
        showFormat()
    }

    /// Updates the controls to match the selection.
    private func showFormat() {
        let format = session.visibleFormat
        if fontBox.currentEditor() == nil { fontBox.stringValue = format.fontName ?? Self.systemFontName }
        if sizeBox.currentEditor() == nil { sizeBox.stringValue = (format.fontSize ?? 14).formatted() }
        let style = session.firstParagraph.paragraph.format.style
        styleMenu.selectItem(at: NamedStyle.allCases.firstIndex(of: style) ?? 0)
        for (index, toggle) in Self.toggles.enumerated() {
            toggleGroup?.setSelected(session.isOn(toggle.0), at: index)
        }
    }

    @objc private func changeFont(_ sender: NSComboBox) {
        if sender === fontBox {
            let families = NSFontManager.shared.availableFontFamilies
            if let family = families.first(where: { $0.localizedCaseInsensitiveCompare(sender.stringValue) == .orderedSame }) {
                change(.fontName(family))
            } else if sender.stringValue.localizedCaseInsensitiveCompare(Self.systemFontName) == .orderedSame {
                change(.fontName(nil))
            } else {
                NSSound.beep()
            }
        } else if let size = try? Double(sender.stringValue, format: .number), size > 0 {
            change(.fontSize(size))
        } else {
            NSSound.beep()
        }
        editor?.focusText()
        showFormat()
    }

    /// The boxes also send what they already show, and then the text keeps following its style.
    private func change(_ change: TextFormatChange) {
        if !session.isVisible(change) { session.perform(.formatText(change)) }
    }

    @objc private func changeToggle(_ sender: NSToolbarItemGroup) {
        session.perform(.toggle(Self.toggles[sender.selectedIndex].0))
        showFormat()
    }

    // MARK: Items

    private enum Item {
        static let style = NSToolbarItem.Identifier("style")
        static let alignment = NSToolbarItem.Identifier("alignment")
        static let spacing = NSToolbarItem.Identifier("spacing")
        static let list = NSToolbarItem.Identifier("list")
        static let table = NSToolbarItem.Identifier("table")
        static let font = NSToolbarItem.Identifier("font")
        static let size = NSToolbarItem.Identifier("size")
        static let toggles = NSToolbarItem.Identifier("toggles")
        static let color = NSToolbarItem.Identifier("color")
        static let highlight = NSToolbarItem.Identifier("highlight")
    }

    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        extraItems.map(\.0) + [Item.style, Item.font, Item.size, Item.toggles, Item.color, Item.highlight, Item.alignment, Item.spacing, Item.list, Item.table]
    }

    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    public func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Item.style: return view(styleMenu, identifier, "Paragraph Style")
        case Item.alignment: return menu(CommandMenus.alignment(), identifier, "text.alignleft", "Alignment")
        case Item.spacing: return menu(CommandMenus.spacing(), identifier, "arrow.up.and.down.text.horizontal", "Spacing")
        case Item.list: return menu(CommandMenus.lists(), identifier, "list.bullet", "List")
        case Item.table: return menu(CommandMenus.table(), identifier, "tablecells", "Table")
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
            group.controlRepresentation = .expanded
            for (item, toggle) in zip(group.subitems, Self.toggles) { item.toolTip = toggle.label }
            if flag {
                toggleGroup = group
                showFormat()
            }
            return group
        default: return extraItems.first { $0.0 == identifier }?.1()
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
