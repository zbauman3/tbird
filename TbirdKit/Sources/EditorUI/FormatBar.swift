import EditorCore
import SwiftUI

/// The strip of controls below the title bar of a document window.
///
/// `body` is the place to move, group, and restyle controls. What they show and do is in
/// `FormatBarModel`, and what the menus hold is in `CommandMenus`.
struct FormatBar<Leading: View>: View {
    let model: FormatBarModel
    /// Controls for features that the editor does not know. They come first.
    @ViewBuilder let leading: Leading

    var body: some View {
        // In a narrow window, groups go on in another row, so that every control stays in reach.
        WrappingRow(spacing: 8, rowSpacing: 4) {
            leading
            StylePicker(model: model).frame(width: 118)
            HStack(spacing: 6) {
                ChoiceField(
                    label: "Font", value: model.fontName, choices: model.fonts,
                    isChosen: model.isCurrentFont, choose: model.chooseFont, cancel: model.focusText
                )
                .frame(width: 140)
                ChoiceField(
                    label: "Font Size", value: model.fontSize, choices: FormatBarModel.sizes,
                    isChosen: model.isCurrentSize, choose: model.chooseSize, cancel: model.focusText
                )
                .frame(width: 58)
            }
            group {
                toggle("Bold", "bold", .bold)
                toggle("Italic", "italic", .italic)
                toggle("Underline", "underline", .underline)
                toggle("Strikethrough", "strikethrough", .strikethrough)
            }
            group {
                menu(CommandMenus.textColor(), "character.textbox")
                menu(CommandMenus.highlight(), "highlighter")
            }
            group {
                menu(CommandMenus.alignment(), "text.alignleft")
                menu(CommandMenus.spacing(), "arrow.up.and.down.text.horizontal")
                menu(CommandMenus.lists(), "list.bullet")
                menu(CommandMenus.table(), "tablecells")
            }
            group { menu(CommandMenus.clipboard(), "doc.on.clipboard") }
            group {
                toggle("Superscript", "textformat.superscript", .superscript)
                toggle("Subscript", "textformat.subscript", .subscript)
            }
            group { menu(CommandMenus.capitalization(), "characters.uppercase") }
            group {
                button("Copy Style", "eyedropper", .copyFormat)
                button("Paste Style", "paintbrush", .pasteFormat)
                button("Clear Formatting", "eraser", .formatText(.clear))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 6)
    }

    // MARK: Controls

    private func group(@ViewBuilder _ controls: () -> some View) -> some View {
        HStack(spacing: 1, content: controls)
    }

    private func toggle(_ title: String, _ symbol: String, _ toggle: TextToggle) -> some View {
        CommandToggle(model: model, title: title, symbol: symbol, command: .toggle(toggle))
    }

    private func button(_ title: String, _ symbol: String, _ command: EditorCommand) -> some View {
        CommandButton(model: model, title: title, symbol: symbol, command: command)
    }

    private func menu(_ list: CommandList, _ symbol: String) -> some View {
        CommandMenu(model: model, list: list, symbol: symbol)
    }
}

// Each control is a view of its own, so that a change only redraws the ones that show it.

/// A button that stays on while its command is active.
private struct CommandToggle: View {
    let model: FormatBarModel, title: String, symbol: String, command: EditorCommand

    var body: some View {
        Toggle(isOn: Binding { model.active.contains(command) } set: { _ in model.run(command) }) {
            Image(systemName: symbol)
        }
        .toggleStyle(BarToggleStyle())
        .disabled(model.unavailable.contains(command))
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct CommandButton: View {
    let model: FormatBarModel, title: String, symbol: String, command: EditorCommand

    var body: some View {
        Button { model.run(command) } label: { Image(systemName: symbol) }
            .buttonStyle(BarButtonStyle())
            .disabled(model.unavailable.contains(command))
            .help(title)
            .accessibilityLabel(title)
    }
}

private struct CommandMenu: View {
    let model: FormatBarModel, list: CommandList, symbol: String

    var body: some View {
        Menu { CommandListItems(model: model, list: list) } label: {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                Image(systemName: "chevron.down").imageScale(.small).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(BarButtonStyle())
        .fixedSize()
        .help(list.title)
        .accessibilityLabel(list.title)
    }
}

private struct StylePicker: View {
    let model: FormatBarModel

    var body: some View {
        Picker("Paragraph style", selection: Binding { model.paragraphStyle } set: { model.run(.formatParagraphs(.style($0))) }) {
            ForEach(NamedStyle.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .help("Paragraph Style")
    }
}

/// The entries of a list, for the inside of a SwiftUI menu. SwiftUI asks for them when the menu opens.
struct CommandListItems: View {
    let model: FormatBarModel, list: CommandList

    var body: some View {
        ForEach(list.entries.indices, id: \.self) { index in
            switch list.entries[index] {
            case .item(let item): CommandListItem(model: model, item: item)
            case .submenu(let list): Menu(list.title) { CommandListItems(model: model, list: list) }
            case .section(let list): Section(list.title) { CommandListItems(model: model, list: list) }
            case .divider: Divider()
            }
        }
    }
}

private struct CommandListItem: View {
    let model: FormatBarModel, item: CommandList.Item

    var body: some View {
        // Only a toggle can have a checkmark.
        Toggle(isOn: Binding { model.isActive(item) } set: { _ in model.run(item) }) {
            Label { Text(item.title) } icon: { if let image = item.image { Image(nsImage: image) } }
        }
        .disabled(!model.canRun(item))
        .accessibilityLabel(item.spoken ?? item.title)
    }
}
