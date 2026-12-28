import AppKit
import EditorCore

/// A titled list of commands, as data. `menu()` makes a menu of the menu bar from it, and
/// `CommandListItems` shows it in SwiftUI, so both always offer the same.
struct CommandList {
    enum Entry {
        case item(Item)
        case submenu(CommandList)
        /// Entries below a title, in the same menu.
        case section(CommandList)
        case divider
    }

    struct Item {
        enum Job {
            case command(EditorCommand)
            /// Something that is not an editor command, such as opening a sheet.
            case action(Selector)
        }

        let title: String
        let job: Job
        var key = "", modifiers: NSEvent.ModifierFlags = .command
        var symbol: String?, color: DocumentColor?
        /// What VoiceOver says, if the title only makes sense below its header.
        var spoken: String?

        @MainActor var image: NSImage? {
            if let symbol { return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            return color.map(Self.swatch)
        }

        @MainActor private static func swatch(_ color: DocumentColor) -> NSImage {
            NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
                let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                NSColor(color).setFill()
                circle.fill()
                NSColor.separatorColor.setStroke()
                circle.stroke()
                return true
            }
        }
    }

    let title: String
    let entries: [Entry]

    init(_ title: String, _ entries: [Entry]) {
        self.title = title
        self.entries = entries
    }

    /// Every item, also those in submenus.
    var items: [Item] {
        entries.flatMap { entry -> [Item] in
            switch entry {
            case .item(let item): [item]
            case .submenu(let list), .section(let list): list.items
            case .divider: []
            }
        }
    }
}

extension CommandList.Entry {
    static func command(
        _ title: String, _ command: EditorCommand, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
        symbol: String? = nil, color: DocumentColor? = nil, spoken: String? = nil
    ) -> Self {
        .item(.init(title: title, job: .command(command), key: key, modifiers: modifiers, symbol: symbol, color: color, spoken: spoken))
    }

    static func action(_ title: String, _ action: Selector, _ key: String = "", spoken: String? = nil) -> Self {
        .item(.init(title: title, job: .action(action), key: key, spoken: spoken))
    }
}

// MARK: Menus of AppKit

/// Carries a command in a menu item.
final class CommandBox: NSObject {
    let command: EditorCommand

    init(_ command: EditorCommand) {
        self.command = command
    }
}

@MainActor
extension CommandList {
    func menu() -> NSMenu {
        NSMenu(title, menuItems)
    }

    private var menuItems: [NSMenuItem] {
        entries.flatMap { entry -> [NSMenuItem] in
            switch entry {
            case .item(let item): [item.menuItem()]
            case .submenu(let list): [NSMenuItem(submenu: list.menu())]
            case .section(let list): [.sectionHeader(title: list.title)] + list.menuItems
            case .divider: [.separator()]
            }
        }
    }
}

@MainActor
extension CommandList {
    /// SwiftUI ignores accessibility labels on the items of menus, so this adds them to a menu that SwiftUI made from
    /// this list. Any other menu stays as it is.
    func addSpokenNames(to menu: NSMenu) {
        let made = menu.items.filter { !$0.isSeparatorItem && !$0.isSectionHeader }
        guard made.map(\.title) == items.map(\.title) else { return }
        for (menuItem, item) in zip(made, items) {
            if let spoken = item.spoken { menuItem.setAccessibilityLabel(spoken) }
        }
    }
}

@MainActor
extension CommandList.Item {
    /// The responder chain finds who runs it.
    func menuItem() -> NSMenuItem {
        let item: NSMenuItem
        switch job {
        case .command(let command):
            item = NSMenuItem(title: title, action: #selector(EditorViewController.runCommand(_:)), keyEquivalent: key)
            item.representedObject = CommandBox(command)
        case .action(let action): item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        }
        item.keyEquivalentModifierMask = modifiers
        item.image = image
        if let spoken { item.setAccessibilityLabel(spoken) }
        return item
    }
}

extension NSMenu {
    convenience init(_ title: String, _ items: [NSMenuItem]) {
        self.init(title: title)
        self.items = items
    }
}

extension NSMenuItem {
    /// An item with a submenu of the same name.
    convenience init(submenu: NSMenu) {
        self.init(title: submenu.title, action: nil, keyEquivalent: "")
        self.submenu = submenu
    }
}
