import BarControls
import EditorCore
import SwiftUI

/// One control of the format bar, as data. The bar is made from `groups`, and so are the list of buttons that
/// `FormatBarModel` follows and the tests.
enum BarControl {
    case paragraphStyle, font, fontSize
    /// Stays on while the text looks that way.
    case toggle(String, symbol: String, TextToggle)
    case button(String, symbol: String, EditorCommand)
    /// Something that asks for more first, such as an address.
    case action(String, symbol: String, Selector)
    case menu(CommandList, symbol: String)
    /// Menus whose pictures show the color that the text has.
    case textColor, highlight
    /// How large the document looks. This changes nothing in it.
    case zoom

    /// The controls that belong together, and the space between them at the smallest size.
    struct Group {
        var spacing: CGFloat = 1
        let controls: [BarControl]
        /// Only buttons get a common background. Boxes, such as the one for the font, have their own.
        var isShaded: Bool { !controls.contains(where: \.hasBackground) }
    }

    /// This is the place to add, move, and group controls.
    @MainActor static let groups = [
        Group(controls: [.menu(CommandMenus.clipboard(), symbol: "doc.on.clipboard")]),
        Group(controls: [.paragraphStyle]),
        Group(spacing: 6, controls: [.font, .fontSize]),
        Group(controls: [
            .toggle("Bold", symbol: "bold", .bold),
            .toggle("Italic", symbol: "italic", .italic),
            .toggle("Underline", symbol: "underline", .underline),
            .toggle("Strikethrough", symbol: "strikethrough", .strikethrough),
        ]),
        Group(controls: [
            .textColor,
            .highlight,
        ]),
        Group(controls: [
            .menu(CommandMenus.alignment(), symbol: "text.alignleft"),
            .menu(CommandMenus.spacing(), symbol: "arrow.up.and.down.text.horizontal"),
            .menu(CommandMenus.lists(), symbol: "list.bullet"),
        ]),
        Group(controls: [
            .action("Link", symbol: "link", #selector(EditorViewController.editLink(_:))),
            .menu(CommandMenus.table(), symbol: "tablecells"),
        ]),
        Group(controls: [
            .toggle("Superscript", symbol: "textformat.superscript", .superscript),
            .toggle("Subscript", symbol: "textformat.subscript", .subscript),
            .menu(CommandMenus.capitalization(), symbol: "characters.uppercase"),
        ]),
        Group(controls: [.button("Clear Styles", symbol: "paintbrush.slash", .formatText(.clear))]),
        Group(controls: [.zoom]),
    ]

    @MainActor static var all: [BarControl] { groups.flatMap(\.controls) }

    /// The command of a control that is a button of its own.
    var command: EditorCommand? {
        switch self {
        case .toggle(_, _, let toggle): .toggle(toggle)
        case .button(_, _, let command): command
        case .paragraphStyle, .font, .fontSize, .menu, .action, .textColor, .highlight, .zoom: nil
        }
    }

    @MainActor var menu: CommandList? {
        switch self {
        case .menu(let list, _): list
        case .textColor: CommandMenus.textColor()
        case .highlight: CommandMenus.highlight()
        case .paragraphStyle, .font, .fontSize, .toggle, .button, .action, .zoom: nil
        }
    }

    private var hasBackground: Bool {
        switch self {
        case .paragraphStyle, .font, .fontSize, .zoom: true
        case .toggle, .button, .action, .menu, .textColor, .highlight: false
        }
    }

    var symbol: String? {
        switch self {
        case .toggle(_, let symbol, _), .button(_, let symbol, _), .action(_, let symbol, _), .menu(_, let symbol): symbol
        case .paragraphStyle, .font, .fontSize, .textColor, .highlight, .zoom: nil
        }
    }
}

/// The strip of controls below the title bar of a document window.
///
/// Which controls there are is in `BarControl`, what they show and do is in `FormatBarModel`, and what the menus
/// hold is in `CommandMenus`.
struct FormatBar<Leading: View>: View {
    let model: FormatBarModel
    /// Controls for features that the editor does not know. They come first.
    @ViewBuilder let leading: Leading
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.barScale) private var scale

    var body: some View {
        // In a narrow window, groups go on in another row, so that every control stays in reach.
        WrappingRow(spacing: scale(8), rowSpacing: scale(4)) {
            leading
            ForEach(BarControl.groups.indices, id: \.self) { index in
                let group = BarControl.groups[index]
                BarGroup(spacing: group.spacing, isShaded: group.isShaded) {
                    ForEach(group.controls.indices, id: \.self) { BarControlView(model: model, control: group.controls[$0]) }
                }
            }
        }
        // Here, so that all controls look the same in a window that is not active.
        .opacity(appearsActive ? 1 : 0.6)
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 6)
    }
}

// Each control is a view of its own, so that a change only redraws the ones that show it. `BarControlView` must not
// read anything from the model itself.

private struct BarControlView: View {
    let model: FormatBarModel, control: BarControl
    @Environment(\.barScale) private var scale

    var body: some View {
        switch control {
        case .paragraphStyle: StylePicker(model: model).frame(width: scale(118))
        case .font: FontField(model: model).frame(width: scale(140))
        case .fontSize: FontSizeField(model: model).frame(width: scale(58))
        case .toggle(let title, let symbol, let toggle): CommandToggle(model: model, title: title, symbol: symbol, command: .toggle(toggle))
        case .button(let title, let symbol, let command): CommandButton(model: model, title: title, symbol: symbol, command: command)
        case .action(let title, let symbol, let action): ActionButton(model: model, title: title, symbol: symbol, action: action)
        case .menu(let list, let symbol): CommandMenu(model: model, list: list) { Image(systemName: symbol) }
        case .textColor: TextColorMenu(model: model)
        case .highlight: HighlightMenu(model: model)
        case .zoom: ZoomField(model: model).frame(width: scale(96))
        }
    }
}

private struct FontField: View {
    let model: FormatBarModel

    var body: some View {
        ChoiceField(
            label: "Font", value: model.fontName, choices: model.fonts,
            isChosen: model.isCurrentFont, choose: model.chooseFont, cancel: model.focusText
        )
    }
}

private struct FontSizeField: View {
    let model: FormatBarModel

    var body: some View {
        ChoiceField(
            label: "Font Size", value: model.fontSize, choices: FormatBarModel.sizes,
            isChosen: model.isCurrentSize, choose: model.chooseSize, cancel: model.focusText
        )
    }
}

private struct ZoomField: View {
    let model: FormatBarModel

    var body: some View {
        StepField(
            label: "Zoom", value: model.zoomText,
            less: .init(label: "Zoom Out", isEnabled: model.zoom > FormatBarModel.zoomLimits.lowerBound) { model.stepZoom(.backward) },
            more: .init(label: "Zoom In", isEnabled: model.zoom < FormatBarModel.zoomLimits.upperBound) { model.stepZoom(.forward) },
            choose: model.chooseZoom, cancel: model.focusText
        )
    }
}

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

private struct ActionButton: View {
    let model: FormatBarModel, title: String, symbol: String, action: Selector

    var body: some View {
        Button { model.run(action) } label: { Image(systemName: symbol) }
            .buttonStyle(BarButtonStyle())
            .help(title)
            .accessibilityLabel(title)
    }
}

private struct TextColorMenu: View {
    let model: FormatBarModel

    var body: some View {
        // As on the page, dark colors are lighter in dark mode.
        let color = model.textColor.map { Color(nsColor: .legible($0)) } ?? .primary
        CommandMenu(model: model, list: CommandMenus.textColor()) { BarColorPicture(.text, color: color) }
            .accessibilityValue(model.textColorName)
    }
}

private struct HighlightMenu: View {
    let model: FormatBarModel

    var body: some View {
        // On the page, highlights are the same in dark mode.
        let color = model.highlight.map { Color(nsColor: NSColor($0)) }
        CommandMenu(model: model, list: CommandMenus.highlight()) { BarColorPicture(.highlight, color: color) }
            .accessibilityValue(model.highlightName)
    }
}

private struct CommandMenu<Picture: View>: View {
    let model: FormatBarModel, list: CommandList
    @ViewBuilder let picture: Picture
    @Environment(\.barScale) private var scale

    var body: some View {
        Menu { CommandListItems(model: model, list: list) } label: {
            HStack(spacing: scale(3)) {
                picture
                BarMenuArrow().imageScale(.small).foregroundStyle(.secondary).accessibilityHidden(true)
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
        BarPicker(
            "Paragraph style", selection: Binding { model.paragraphStyle } set: { model.run(.formatParagraphs(.style($0))) },
            choices: NamedStyle.allCases, title: \.title
        )
        .help("Paragraph Style")
    }
}

/// The entries of a list, for the inside of a SwiftUI menu. SwiftUI asks for them when the menu opens.
/// `CommandList.addSpokenNames` adds what VoiceOver says, because SwiftUI leaves that out.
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
    }
}
