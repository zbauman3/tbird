import AppKit
import EditorCore

/// Carries a command in a menu or toolbar item.
final class CommandBox: NSObject {
    let command: EditorCommand

    init(_ command: EditorCommand) {
        self.command = command
    }
}

/// Builds menus of editor commands. The menu bar, toolbar, and format bar share these.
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

    static func format() -> NSMenu {
        NSMenu("Format", [
            NSMenuItem("Font", [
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
                NSMenuItem(submenu: weight()),
                NSMenuItem("Baseline", [
                    item("Superscript", .toggle(.superscript), "+", [.command, .control]),
                    item("Subscript", .toggle(.subscript), "-", [.command, .control]),
                ]),
                NSMenuItem(submenu: letterSpacing()),
                item("Small Caps", .toggle(.smallCaps)),
            ]),
            NSMenuItem(submenu: textColor()),
            NSMenuItem(submenu: highlight()),
            .separator(),
            NSMenuItem(submenu: paragraphStyles()),
            NSMenuItem(submenu: alignment()),
            NSMenuItem(submenu: spacing()),
            NSMenuItem(submenu: lists()),
            .separator(),
            NSMenuItem(submenu: capitalization()),
            .separator(),
            item("Copy Style", .copyFormat, "c", [.command, .option]),
            item("Paste Style", .pasteFormat, "v", [.command, .option]),
            item("Clear Formatting", .formatText(.clear), "\\"),
        ])
    }

    static func weight() -> NSMenu {
        NSMenu("Weight", FontWeight.allCases.map {
            item($0.rawValue.capitalized, .formatText(.fontWeight($0 == .regular ? nil : $0)))
        })
    }

    static func letterSpacing() -> NSMenu {
        NSMenu("Letter Spacing", [
            item("Normal", .formatText(.letterSpacing(nil))),
            item("Tight", .formatText(.letterSpacing(-0.5))),
            item("Loose", .formatText(.letterSpacing(1))),
            item("Very Loose", .formatText(.letterSpacing(2.5))),
            .separator(),
            NSMenuItem(title: "Custom…", action: #selector(EditorViewController.chooseLetterSpacing(_:)), keyEquivalent: ""),
        ])
    }

    static func capitalization() -> NSMenu {
        NSMenu("Capitalization", [
            item("Make Uppercase", .changeCase(.uppercase)),
            item("Make Lowercase", .changeCase(.lowercase)),
            item("Make Title Case", .changeCase(.titleCase)),
        ])
    }

    /// Ways to copy and paste. They act on the document even when another control has the keyboard.
    static func clipboard(for textView: EditorTextView) -> NSMenu {
        func item(_ verb: String, _ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = textView
            item.setAccessibilityLabel("\(verb) \(title)")
            return item
        }
        return NSMenu("Copy and Paste", [
            .sectionHeader(title: "Copy"),
            item("Copy", "With Format", #selector(NSText.copy(_:))),
            item("Copy", "Without Format", #selector(EditorTextView.copyWithoutFormatting(_:))),
            .sectionHeader(title: "Paste"),
            item("Paste", "With Format", #selector(NSText.paste(_:))),
            item("Paste", "Without Format", #selector(EditorTextView.pasteWithoutFormatting(_:))),
            item("Paste", "With Destination Format", #selector(NSTextView.pasteAsPlainText(_:))),
        ])
    }

    static func paragraphStyles() -> NSMenu {
        NSMenu("Paragraph Style", NamedStyle.allCases.map { style in
            let key = style == .normal ? "0" : style.headingLevel.map(String.init) ?? ""
            return item(style.title, .formatParagraphs(.style(style)), key, [.command, .option])
        })
    }

    static func alignment() -> NSMenu {
        NSMenu("Alignment", [
            symbolItem("Align Left", "text.alignleft", .formatParagraphs(.alignment(.left)), "{"),
            symbolItem("Center", "text.aligncenter", .formatParagraphs(.alignment(.center)), "|"),
            symbolItem("Align Right", "text.alignright", .formatParagraphs(.alignment(.right)), "}"),
            symbolItem("Justify", "text.justify", .formatParagraphs(.alignment(.justified)), "|", [.command, .option]),
            .separator(),
            symbolItem("Increase Indent", "increase.indent", .formatParagraphs(.indent(by: 1)), "]"),
            symbolItem("Decrease Indent", "decrease.indent", .formatParagraphs(.indent(by: -1)), "["),
        ])
    }

    static func spacing() -> NSMenu {
        func custom(_ title: String, _ action: Selector) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: "")
        }
        return NSMenu("Spacing", [
            item("Single", .formatParagraphs(.lineSpacing(1))),
            item("1.15", .formatParagraphs(.lineSpacing(nil))),
            item("1.5", .formatParagraphs(.lineSpacing(1.5))),
            item("Double", .formatParagraphs(.lineSpacing(2))),
            custom("Custom Line Spacing…", #selector(EditorViewController.chooseLineSpacing(_:))),
            .separator(),
            item("Automatic Space Before", .formatParagraphs(.spaceBefore(nil))),
            item("No Space Before", .formatParagraphs(.spaceBefore(0))),
            custom("Custom Space Before…", #selector(EditorViewController.chooseSpaceBefore(_:))),
            .separator(),
            item("Automatic Space After", .formatParagraphs(.spaceAfter(nil))),
            item("No Space After", .formatParagraphs(.spaceAfter(0))),
            custom("Custom Space After…", #selector(EditorViewController.chooseSpaceAfter(_:))),
        ])
    }

    static func lists() -> NSMenu {
        NSMenu("List", [
            symbolItem("Bulleted List", "list.bullet", .toggleList(.bulleted), "8", [.command, .shift]),
            symbolItem("Numbered List", "list.number", .toggleList(.numbered), "7", [.command, .shift]),
            symbolItem("Checklist", "checklist", .toggleList(.checklist), "9", [.command, .shift]),
            .separator(),
            item("Mark as Checked", .toggleChecked, "u", [.command, .shift]),
            NSMenuItem("Bullet Color", [item("Automatic", .formatParagraphs(.markerColor(nil))), .separator()]
                + NamedColor.text.map { swatch($0, .formatParagraphs(.markerColor($0.color))) }),
        ])
    }

    static func table() -> NSMenu {
        func custom(_ title: String, _ action: Selector) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: "")
        }
        let borderColors = [item("Automatic", .formatCells(.borderColor(nil))), .separator()]
            + NamedColor.text.map { swatch($0, .formatCells(.borderColor($0.color))) }
        return NSMenu("Table", [
            custom("Insert Table…", #selector(EditorViewController.chooseTableSize(_:))),
            .separator(),
            item("Add Row Above", .insertTableRow(.before), "\u{F700}", [.option]),
            item("Add Row Below", .insertTableRow(.after), "\u{F701}", [.option]),
            item("Add Column Before", .insertTableColumn(.before), "\u{F702}", [.option, .control]),
            item("Add Column After", .insertTableColumn(.after), "\u{F703}", [.option, .control]),
            .separator(),
            item("Delete Rows", .deleteTableRows),
            item("Delete Columns", .deleteTableColumns),
            item("Delete Table", .deleteTable),
            .separator(),
            custom("Make Columns the Same Width", #selector(EditorViewController.evenOutColumns(_:))),
            custom("Row Height…", #selector(EditorViewController.chooseRowHeight(_:))),
            .separator(),
            NSMenuItem("Cell Color", [item("None", .formatCells(.background(nil))), .separator()]
                + NamedColor.highlight.map { swatch($0, .formatCells(.background($0.color))) }),
            NSMenuItem("Border Color", borderColors),
            NSMenuItem("Border Width", [
                item("None", .formatCells(.borderWidth(0))), item("Thin", .formatCells(.borderWidth(1))),
                item("Medium", .formatCells(.borderWidth(2))), item("Thick", .formatCells(.borderWidth(4))),
            ]),
            NSMenuItem("Cell Padding", [
                item("Small", .formatCells(.padding(2))), item("Normal", .formatCells(.padding(6))),
                item("Large", .formatCells(.padding(12))),
            ]),
            NSMenuItem("Vertical Alignment", VerticalAlignment.allCases.map {
                item($0.rawValue.capitalized, .formatCells(.verticalAlignment($0)))
            }),
        ])
    }

    private static func symbolItem(
        _ title: String, _ symbol: String, _ command: EditorCommand, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = item(title, command, key, modifiers)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    static func textColor() -> NSMenu {
        NSMenu("Text Color", [item("Automatic", .formatText(.color(nil))), .separator()]
            + NamedColor.text.map { swatch($0, .formatText(.color($0.color))) }
            + [.separator(), NSMenuItem(title: "Show Colors", action: #selector(NSApplication.orderFrontColorPanel(_:)), keyEquivalent: "C")])
    }

    static func highlight() -> NSMenu {
        NSMenu("Highlight", [item("None", .formatText(.highlight(nil))), .separator()]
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

    convenience init(_ title: String, _ items: [NSMenuItem]) { self.init(submenu: NSMenu(title, items)) }
}
