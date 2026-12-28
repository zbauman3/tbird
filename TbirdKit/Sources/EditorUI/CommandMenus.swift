import AppKit
import EditorCore

/// The menus of editor commands. The menu bar, the contextual menu, and the format bar share these.
@MainActor
enum CommandMenus {
    static func format() -> CommandList {
        CommandList("Format", [
            submenu("Font", [
                .command("Bold", .toggle(.bold), "b"),
                .command("Italic", .toggle(.italic), "i"),
                .command("Underline", .toggle(.underline), "u"),
                .command("Strikethrough", .toggle(.strikethrough), "x", [.command, .shift]),
                .divider,
                submenu("Baseline", [
                    .command("Superscript", .toggle(.superscript), "+", [.command, .control]),
                    .command("Subscript", .toggle(.subscript), "-", [.command, .control]),
                ]),
            ]),
            .submenu(textColor()),
            .submenu(highlight()),
            .divider,
            .submenu(paragraphStyles()),
            .submenu(alignment()),
            .submenu(spacing()),
            .submenu(lists()),
            .divider,
            .submenu(capitalization()),
            .divider,
            .command("Copy Style", .copyFormat, "c", [.command, .option]),
            .command("Paste Style", .pasteFormat, "v", [.command, .option]),
            .command("Clear Formatting", .formatText(.clear), "\\"),
        ])
    }

    static func capitalization() -> CommandList {
        CommandList("Capitalization", [
            .command("Make Uppercase", .changeCase(.uppercase)),
            .command("Make Lowercase", .changeCase(.lowercase)),
            .command("Make Title Case", .changeCase(.titleCase)),
        ])
    }

    /// Ways to copy and paste. They act on the document even when another control has the keyboard.
    static func clipboard() -> CommandList {
        CommandList("Copy and Paste", [
            .section(CommandList("Copy", [
                .action("With Format", #selector(NSText.copy(_:)), spoken: "Copy With Format"),
                .action("Without Format", #selector(EditorTextView.copyWithoutFormatting(_:)), spoken: "Copy Without Format"),
                .command("Styles Only", .copyFormat, spoken: "Copy Styles Only"),
            ])),
            .section(CommandList("Paste", [
                .action("With Format", #selector(NSText.paste(_:)), spoken: "Paste With Format"),
                .action("Without Format", #selector(EditorTextView.pasteWithoutFormatting(_:)), spoken: "Paste Without Format"),
                .action("With Destination Format", #selector(NSTextView.pasteAsPlainText(_:)), spoken: "Paste With Destination Format"),
                .command("Styles Only", .pasteFormat, spoken: "Paste Styles Only"),
            ])),
        ])
    }

    static func paragraphStyles() -> CommandList {
        CommandList("Paragraph Style", NamedStyle.allCases.map { style in
            let key = style == .normal ? "0" : style.headingLevel.map(String.init) ?? ""
            return .command(style.title, .formatParagraphs(.style(style)), key, [.command, .option])
        })
    }

    static func alignment() -> CommandList {
        CommandList("Alignment", [
            .command("Align Left", .formatParagraphs(.alignment(.left)), "{", symbol: "text.alignleft"),
            .command("Center", .formatParagraphs(.alignment(.center)), "|", symbol: "text.aligncenter"),
            .command("Align Right", .formatParagraphs(.alignment(.right)), "}", symbol: "text.alignright"),
            .command("Justify", .formatParagraphs(.alignment(.justified)), "|", [.command, .option], symbol: "text.justify"),
            .divider,
            .command("Increase Indent", .formatParagraphs(.indent(by: 1)), "]", symbol: "increase.indent"),
            .command("Decrease Indent", .formatParagraphs(.indent(by: -1)), "[", symbol: "decrease.indent"),
        ])
    }

    static func spacing() -> CommandList {
        CommandList("Spacing", [
            .command("Single", .formatParagraphs(.lineSpacing(1))),
            .command("1.15", .formatParagraphs(.lineSpacing(nil))),
            .command("1.5", .formatParagraphs(.lineSpacing(1.5))),
            .command("Double", .formatParagraphs(.lineSpacing(2))),
            .action("Custom Line Spacing…", #selector(EditorViewController.chooseLineSpacing(_:))),
            .divider,
            .command("Automatic Space Before", .formatParagraphs(.spaceBefore(nil))),
            .command("No Space Before", .formatParagraphs(.spaceBefore(0))),
            .action("Custom Space Before…", #selector(EditorViewController.chooseSpaceBefore(_:))),
            .divider,
            .command("Automatic Space After", .formatParagraphs(.spaceAfter(nil))),
            .command("No Space After", .formatParagraphs(.spaceAfter(0))),
            .action("Custom Space After…", #selector(EditorViewController.chooseSpaceAfter(_:))),
        ])
    }

    static func lists() -> CommandList {
        CommandList("List", [
            .command("Bulleted List", .toggleList(.bulleted), "8", [.command, .shift], symbol: "list.bullet"),
            .command("Numbered List", .toggleList(.numbered), "7", [.command, .shift], symbol: "list.number"),
            .command("Checklist", .toggleList(.checklist), "9", [.command, .shift], symbol: "checklist"),
            .divider,
            .command("Mark as Checked", .toggleChecked, "u", [.command, .shift]),
            submenu("Bullet Color", [.command("Automatic", .formatParagraphs(.markerColor(nil))), .divider]
                + NamedColor.text.map { swatch($0, .formatParagraphs(.markerColor($0.color))) }),
        ])
    }

    static func table() -> CommandList {
        let borderColors = [.command("Automatic", .formatCells(.borderColor(nil))), .divider]
            + NamedColor.text.map { swatch($0, .formatCells(.borderColor($0.color))) }
        return CommandList("Table", [
            .action("Insert Table…", #selector(EditorViewController.chooseTableSize(_:))),
            .divider,
            .command("Add Row Above", .insertTableRow(.before), "\u{F700}", [.option]),
            .command("Add Row Below", .insertTableRow(.after), "\u{F701}", [.option]),
            .command("Add Column Before", .insertTableColumn(.before), "\u{F702}", [.option, .control]),
            .command("Add Column After", .insertTableColumn(.after), "\u{F703}", [.option, .control]),
            .divider,
            .command("Delete Rows", .deleteTableRows),
            .command("Delete Columns", .deleteTableColumns),
            .command("Delete Table", .deleteTable),
            .divider,
            .action("Make Columns the Same Width", #selector(EditorViewController.evenOutColumns(_:))),
            .action("Row Height…", #selector(EditorViewController.chooseRowHeight(_:))),
            .divider,
            submenu("Cell Color", [.command("None", .formatCells(.background(nil))), .divider]
                + NamedColor.highlight.map { swatch($0, .formatCells(.background($0.color))) }),
            submenu("Border Color", borderColors),
            submenu("Border Width", [
                .command("None", .formatCells(.borderWidth(0))), .command("Thin", .formatCells(.borderWidth(1))),
                .command("Medium", .formatCells(.borderWidth(2))), .command("Thick", .formatCells(.borderWidth(4))),
            ]),
            submenu("Cell Padding", [
                .command("Small", .formatCells(.padding(2))), .command("Normal", .formatCells(.padding(6))),
                .command("Large", .formatCells(.padding(12))),
            ]),
            submenu("Vertical Alignment", VerticalAlignment.allCases.map {
                .command($0.rawValue.capitalized, .formatCells(.verticalAlignment($0)))
            }),
        ])
    }

    static func textColor() -> CommandList {
        CommandList("Text Color", [.command("Automatic", .formatText(.color(nil))), .divider]
            + NamedColor.text.map { swatch($0, .formatText(.color($0.color))) }
            + [.divider, .action("Show Colors", #selector(NSApplication.orderFrontColorPanel(_:)), "C")])
    }

    static func highlight() -> CommandList {
        CommandList("Highlight", [.command("None", .formatText(.highlight(nil))), .divider]
            + NamedColor.highlight.map { swatch($0, .formatText(.highlight($0.color))) })
    }

    private static func swatch(_ color: NamedColor, _ command: EditorCommand) -> CommandList.Entry {
        .command(color.name, command, color: color.color)
    }

    private static func submenu(_ title: String, _ entries: [CommandList.Entry]) -> CommandList.Entry {
        .submenu(CommandList(title, entries))
    }
}
