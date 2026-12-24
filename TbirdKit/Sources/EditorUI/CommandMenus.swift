import AppKit
import EditorCore

/// Carries a command in a menu or toolbar item.
final class CommandBox: NSObject {
    let command: EditorCommand

    init(_ command: EditorCommand) {
        self.command = command
    }
}

/// Builds menus of editor commands. The menu bar and the toolbar share these.
@MainActor
enum CommandMenus {
    static func item(
        _ title: String, _ command: EditorCommand, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(EditorViewController.runCommand(_:)), keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.representedObject = CommandBox(command)
        return item
    }

    static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.items = items
        return menu
    }

    static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu(title, items)
        return item
    }

    static func format() -> NSMenu {
        menu("Format", [
            submenu("Font", [
                NSMenuItem(title: "Show Fonts", action: #selector(NSFontManager.orderFrontFontPanel(_:)), keyEquivalent: "t"),
                .separator(),
                item("Bold", .toggle(.bold), "b"),
                item("Italic", .toggle(.italic), "i"),
                item("Underline", .toggle(.underline), "u"),
                item("Strikethrough", .toggle(.strikethrough), "x", [.command, .shift]),
                .separator(),
                item("Bigger", .changeFontSize(by: 1), "+"),
                item("Smaller", .changeFontSize(by: -1), "-"),
                .separator(),
                submenu("Weight", FontWeight.allCases.map {
                    item($0.rawValue.capitalized, .formatText(.fontWeight($0 == .regular ? nil : $0)))
                }),
                submenu("Baseline", [
                    item("Superscript", .toggle(.superscript), "+", [.command, .control]),
                    item("Subscript", .toggle(.subscript), "-", [.command, .control]),
                ]),
                submenu("Letter Spacing", [
                    item("Normal", .formatText(.letterSpacing(nil))),
                    item("Tight", .formatText(.letterSpacing(-0.5))),
                    item("Loose", .formatText(.letterSpacing(1))),
                    item("Very Loose", .formatText(.letterSpacing(2.5))),
                    .separator(),
                    NSMenuItem(title: "Custom…", action: #selector(EditorViewController.chooseLetterSpacing(_:)), keyEquivalent: ""),
                ]),
                item("Small Caps", .toggle(.smallCaps)),
            ]),
            submenuItem(textColor()),
            submenuItem(highlight()),
            submenu("Capitalization", [
                item("Make Uppercase", .changeCase(.uppercase)),
                item("Make Lowercase", .changeCase(.lowercase)),
                item("Make Title Case", .changeCase(.titleCase)),
            ]),
            .separator(),
            item("Copy Style", .copyFormat, "c", [.command, .option]),
            item("Paste Style", .pasteFormat, "v", [.command, .option]),
            item("Clear Formatting", .formatText(.clear), "\\"),
        ])
    }

    static func textColor() -> NSMenu {
        menu("Text Color", [item("Automatic", .formatText(.color(nil))), .separator()]
            + NamedColor.text.map { swatch($0, .formatText(.color($0.color))) }
            + [.separator(), NSMenuItem(title: "Show Colors", action: #selector(NSApplication.orderFrontColorPanel(_:)), keyEquivalent: "C")])
    }

    static func highlight() -> NSMenu {
        menu("Highlight", [item("None", .formatText(.highlight(nil))), .separator()]
            + NamedColor.highlight.map { swatch($0, .formatText(.highlight($0.color))) })
    }

    private static func swatch(_ color: NamedColor, _ command: EditorCommand) -> NSMenuItem {
        let item = item(color.name, command)
        item.image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            NSColor(color.color).setFill()
            circle.fill()
            NSColor.separatorColor.setStroke()
            circle.stroke()
            return true
        }
        return item
    }

    private static func submenuItem(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}
