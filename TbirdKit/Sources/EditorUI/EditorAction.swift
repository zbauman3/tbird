import AppKit
import EditorCore

/// Something that the menus and keys of the editor do, for features that let people choose, such as shortcuts of their
/// own. `EditorViewController.perform(_:)` runs it.
public struct EditorAction: Identifiable {
    /// The names of the menus and its own, such as "Format/Font/Bold". People's choices are saved with it. After renaming
    /// a menu or an item, add the old ID to `renamed`. A test fails otherwise.
    public let id: String
    public let path: [String]
    let item: CommandList.Item

    /// Whether it goes on while its key is held down. Turning bold on and off all the time helps nobody.
    public var repeats: Bool {
        switch item.job {
        case .command(let command):
            switch command {
            case .move, .moveToHeading, .delete, .undo, .redo, .formatParagraphs(.indent): true
            default: false
            }
        case .action(let action):
            [#selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUpAndModifySelection(_:)),
             #selector(NSResponder.moveDownAndModifySelection(_:)), #selector(EditorViewController.zoomIn(_:)), #selector(EditorViewController.zoomOut(_:))].contains(action)
        }
    }

    /// All of them, in the order of the menu bar.
    @MainActor public static let all = [edit(), move(), select(), CommandMenus.format(), CommandMenus.table(), view()].flatMap { actions(in: $0, below: []) }

    /// Old IDs, and what they are called now.
    static let renamed: [String: String] = [:]

    @MainActor private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    @MainActor public static func with(id: String) -> EditorAction? { byID[renamed[id] ?? id] }

    @MainActor private static func actions(in list: CommandList, below path: [String]) -> [EditorAction] {
        let path = path + [list.title]
        return list.entries.flatMap { entry -> [EditorAction] in
            switch entry {
            case .item(let item):
                let path = path + [item.title]
                return [EditorAction(id: path.joined(separator: "/"), path: path, item: item)]
            case .submenu(let list), .section(let list): return actions(in: list, below: path)
            case .divider: return []
            }
        }
    }

    // What the menu bar has beside its lists of commands, and what the arrow keys do.

    @MainActor private static func edit() -> CommandList {
        CommandList("Edit", [
            .command("Undo", .undo),
            .command("Redo", .redo),
            .action("Cut", #selector(NSText.cut(_:))),
        ] + CommandMenus.clipboard().entries + [
            .submenu(CommandList("Delete", [
                .command("Character Before", .delete(.backward, .character)),
                .command("Character After", .delete(.forward, .character)),
                .command("Word Before", .delete(.backward, .word)),
                .command("Word After", .delete(.forward, .word)),
            ])),
            .action("Link…", #selector(EditorViewController.editLink(_:))),
            .command("Remove Link", .setLink(nil)),
            .action("Word Count", #selector(EditorViewController.showWordCount(_:))),
        ])
    }

    @MainActor private static func move() -> CommandList {
        CommandList("Move", [
            .command("Back One Character", .move(.backward, .character, extending: false)),
            .command("Forward One Character", .move(.forward, .character, extending: false)),
            .command("Back One Word", .move(.backward, .word, extending: false)),
            .command("Forward One Word", .move(.forward, .word, extending: false)),
            .action("Up One Line", #selector(NSResponder.moveUp(_:))),
            .action("Down One Line", #selector(NSResponder.moveDown(_:))),
            .command("Back One Paragraph", .move(.backward, .paragraph, extending: false)),
            .command("Forward One Paragraph", .move(.forward, .paragraph, extending: false)),
            .command("Previous Heading", .moveToHeading(.backward)),
            .command("Next Heading", .moveToHeading(.forward)),
            .command("Start of Document", .moveToEdge(.backward, .document, extending: false)),
            .command("End of Document", .moveToEdge(.forward, .document, extending: false)),
        ])
    }

    @MainActor private static func select() -> CommandList {
        CommandList("Select", [
            .command("Word", .selectUnit(.word, .current)),
            .command("Sentence", .selectUnit(.sentence, .current)),
            .command("Paragraph", .selectUnit(.paragraph, .current)),
            .command("Everything", .selectAll),
            .command("Nothing", .collapseSelection(.forward)),
            .submenu(CommandList("Extend", [
                .command("Back One Character", .move(.backward, .character, extending: true)),
                .command("Forward One Character", .move(.forward, .character, extending: true)),
                .command("Back One Word", .move(.backward, .word, extending: true)),
                .command("Forward One Word", .move(.forward, .word, extending: true)),
                .action("Up One Line", #selector(NSResponder.moveUpAndModifySelection(_:))),
                .action("Down One Line", #selector(NSResponder.moveDownAndModifySelection(_:))),
            ])),
        ])
    }

    @MainActor private static func view() -> CommandList {
        CommandList("View", [
            .action("Zoom In", #selector(EditorViewController.zoomIn(_:))),
            .action("Zoom Out", #selector(EditorViewController.zoomOut(_:))),
            .action("Actual Size", #selector(EditorViewController.zoomToActualSize(_:))),
        ])
    }
}

extension EditorViewController {
    /// Returns `false` if it does not apply right now.
    @discardableResult
    public func perform(_ action: EditorAction) -> Bool {
        guard canRun(action.item) else { return false }
        run(action.item)
        return true
    }

    /// Gets each key press in the text before the text does, and before the menu bar. If it returns `true`, nothing else
    /// happens.
    public var interceptKey: (NSEvent) -> Bool {
        get { textView.interceptKey }
        set { textView.interceptKey = newValue }
    }

    // MARK: Items of command lists

    func canRun(_ item: CommandList.Item) -> Bool {
        switch item.job {
        case .command(let command): return session.canPerform(command)
        case .action(let action):
            let menuItem = NSMenuItem(title: item.title, action: action, keyEquivalent: "")
            return switch target(for: action) {
            case let target as any NSMenuItemValidation: target.validateMenuItem(menuItem)
            case let target as any NSUserInterfaceValidations: target.validateUserInterfaceItem(menuItem)
            case let target: target != nil
            }
        }
    }

    func run(_ item: CommandList.Item) {
        switch item.job {
        case .command(let command): session.perform(command)
        case .action(let action): run(action)
        }
    }

    func run(_ action: Selector) { NSApp.sendAction(action, to: target(for: action), from: nil) }

    /// Always this window's document, even while a control in the bar has the keyboard.
    private func target(for action: Selector) -> AnyObject? {
        let candidates: [NSResponder] = [textView, self, NSApp]
        return candidates.first { $0.responds(to: action) }
    }
}
