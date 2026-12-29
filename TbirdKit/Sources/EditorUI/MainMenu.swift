import AppKit

/// Builds the app's menu bar.
@MainActor
public enum MainMenu {
    private static let recentDocuments = RecentDocumentsMenu()
    private static let appearance = AppearanceMenu()
    private static let buttonSize = FormatBarSizeMenu()

    /// Creates the menu bar and registers the Services, Window, and Help menus with the app.
    ///
    /// `updateItem` goes right below the About item, and `appItems` in a group of their own after it.
    /// The app adds items for the formats it knows: `exportItems` and `shareItems` fill menus in
    /// File, and `clipboardItems` go below Paste, and `editItems` at the end of Edit. `helpItems` go in Help, and `developerItems` in
    /// Help > Developer Tools.
    /// `about` replaces the action of the About item.
    public static func install(
        in app: NSApplication, appName: String, about: AboutPanel? = nil, updateItem: NSMenuItem? = nil, appItems: [NSMenuItem] = [],
        exportItems: [NSMenuItem] = [], shareItems: [NSMenuItem] = [], clipboardItems: [NSMenuItem] = [], editItems: [NSMenuItem] = [],
        voiceItems: [NSMenuItem] = [], helpItems: [NSMenuItem] = [], developerItems: [NSMenuItem] = []
    ) {
        let services = NSMenu(title: "Services")
        let aboutItem = item("About \(appName)", about == nil ? #selector(NSApplication.orderFrontStandardAboutPanel(_:)) : #selector(AboutPanel.show(_:)))
        aboutItem.target = about
        // A menu item does not keep its target.
        aboutItem.representedObject = about
        let appMenu = NSMenu(appName, [aboutItem] + [updateItem].compactMap(\.self) + [.separator()] + (appItems.isEmpty ? [] : appItems + [.separator()]) + [
            NSMenuItem(submenu: services),
            .separator(),
            item("Hide \(appName)", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q"),
        ])
        let recentMenu = NSMenu(title: "Open Recent")
        recentMenu.delegate = recentDocuments
        let fileMenu = NSMenu("File", [
            item("New", #selector(NSDocumentController.newDocument(_:)), "n"),
            item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
            NSMenuItem(submenu: recentMenu),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Save…", #selector(NSDocument.save(_:) as (NSDocument) -> (Any?) -> Void), "s"),
            item("Duplicate", #selector(NSDocument.duplicate(_:) as (NSDocument) -> (Any?) -> Void), "s", [.command, .shift]),
            item("Rename…", #selector(NSDocument.rename(_:))),
            item("Move To…", #selector(NSDocument.move(_:))),
            NSMenuItem(submenu: NSMenu("Export To", exportItems)),
            NSMenuItem(submenu: NSMenu("Share", shareItems)),
            item("Browse All Versions…", #selector(NSDocument.browseVersions(_:))),
            .separator(),
            item("Page Setup…", #selector(NSDocument.runPageLayout(_:)), "p", [.command, .shift]),
            item("Print…", #selector(NSDocument.printDocument(_:)), "p"),
        ])
        let editMenu = NSMenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Copy Without Styles", #selector(EditorTextView.copyWithoutStyles(_:))),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste Without Styles", #selector(EditorTextView.pasteWithoutStyles(_:))),
            item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
        ] + clipboardItems + [
            item("Delete", #selector(NSText.delete(_:))),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            NSMenuItem(submenu: NSMenu("Find", [
                find("Find…", .showFindInterface, "f"),
                find("Find and Replace…", .showReplaceInterface, "f", [.command, .option]),
                find("Find Next", .nextMatch, "g"),
                find("Find Previous", .previousMatch, "g", [.command, .shift]),
                find("Use Selection for Find", .setSearchString, "e"),
                item("Jump to Selection", #selector(NSTextView.centerSelectionInVisibleArea(_:)), "j"),
            ])),
            NSMenuItem(submenu: NSMenu("Spelling and Grammar", [
                item("Show Spelling and Grammar", #selector(NSText.showGuessPanel(_:)), ":"),
                item("Check Document Now", #selector(NSText.checkSpelling(_:)), ";"),
                .separator(),
                item("Check Spelling While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:))),
                item("Check Grammar With Spelling", #selector(NSTextView.toggleGrammarChecking(_:))),
                item("Correct Spelling Automatically", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:))),
            ])),
            NSMenuItem(submenu: NSMenu("Substitutions", [
                item("Show Substitutions", #selector(NSTextView.orderFrontSubstitutionsPanel(_:))),
                .separator(),
                item("Smart Copy/Paste", #selector(NSTextView.toggleSmartInsertDelete(_:))),
                item("Smart Quotes", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))),
                item("Smart Dashes", #selector(NSTextView.toggleAutomaticDashSubstitution(_:))),
                item("Smart Links", #selector(NSTextView.toggleAutomaticLinkDetection(_:))),
                item("Text Replacement", #selector(NSTextView.toggleAutomaticTextReplacement(_:))),
            ])),
            item("Word Count", #selector(EditorViewController.showWordCount(_:)), "w", [.command, .control]),
            .separator(),
            item("Link…", #selector(EditorViewController.editLink(_:)), "k"),
            CommandList.Item(title: "Remove Link", job: .command(.setLink(nil))).menuItem(),
        ] + (editItems.isEmpty ? [] : [.separator()] + editItems))
        let viewMenu = NSMenu("View", [
            item("Actual Size", #selector(EditorViewController.zoomToActualSize(_:)), "0"),
            item("Zoom In", #selector(EditorViewController.zoomIn(_:)), ">"),
            item("Zoom Out", #selector(EditorViewController.zoomOut(_:)), "<"),
            .separator(),
            NSMenuItem(submenu: NSMenu("Appearance", appearance.items())),
            NSMenuItem(submenu: NSMenu("Button Size", buttonSize.items())),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        let windowMenu = NSMenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        let helpMenu = NSMenu("Help", helpItems + (developerItems.isEmpty ? [] : [NSMenuItem(submenu: NSMenu("Developer Tools", developerItems))]))

        let voiceMenus = voiceItems.isEmpty ? [] : [NSMenu("Voice", voiceItems)]
        app.mainMenu = NSMenu("Main", ([appMenu, fileMenu, editMenu, CommandMenus.format().menu(), CommandMenus.table().menu()] + voiceMenus + [viewMenu, windowMenu, helpMenu]).map(NSMenuItem.init(submenu:)))
        app.servicesMenu = services
        app.windowsMenu = windowMenu
        app.helpMenu = helpMenu
    }

    private static func find(
        _ title: String, _ action: NSTextFinder.Action, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = item(title, #selector(NSTextView.performTextFinderAction(_:)), key, modifiers)
        item.tag = action.rawValue
        return item
    }

    private static func item(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
