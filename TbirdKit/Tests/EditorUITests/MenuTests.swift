import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
private func allItems(_ menu: NSMenu) -> [NSMenuItem] {
    menu.items.flatMap { [$0] + ($0.submenu.map(allItems) ?? []) }
}

@MainActor
@Test func shortcutsAreNotUsedTwice() throws {
    MainMenu.install(in: .shared, appName: "tbird")
    let menu = try #require(NSApplication.shared.mainMenu)
    let shortcuts = allItems(menu).filter { !$0.keyEquivalent.isEmpty }.map { item in
        // An uppercase letter means Shift, whether or not Shift is in the mask.
        let key = item.keyEquivalent
        let shift = key != key.lowercased() || item.keyEquivalentModifierMask.contains(.shift)
        let mask = item.keyEquivalentModifierMask.subtracting(.shift)
        return "\(mask.rawValue) \(shift) \(key.lowercased())"
    }
    #expect(shortcuts.count == Set(shortcuts).count, "\(Dictionary(grouping: shortcuts) { $0 }.filter { $1.count > 1 }.keys)")
}

@MainActor
@Test func menuItemsRunCommandsAndShowState() throws {
    let session = EditorSession(document: RichDocument(text: "one"))
    let editor = EditorViewController(session: session)
    let bold = try #require(allItems(CommandMenus.format()).first { $0.title == "Bold" })
    session.perform(.selectAll)
    #expect(editor.validateMenuItem(bold))
    #expect(bold.state == .off)
    editor.runCommand(bold)
    #expect(session.isOn(.bold))
    _ = editor.validateMenuItem(bold)
    #expect(bold.state == .on)
}

@MainActor
@Test func everyWeightAndToggleRenders() {
    let renderer = DocumentRenderer()
    for family in [nil, "Helvetica Neue", "Georgia", "No Such Font"] {
        for weight in FontWeight.allCases {
            var format = TextFormat()
            format.fontName = family
            format.fontWeight = weight
            format.bold = true
            format.italic = true
            format.smallCaps = true
            let attributes = renderer.typingAttributes(format, in: ParagraphFormat(), cell: nil, marker: nil)
            #expect((attributes[.font] as? NSFont)?.pointSize == 14)
        }
    }
}

/// A missing symbol name gives an item with no picture, which is easy to miss.
@MainActor
@Test func toolbarItemsAllHavePictures() {
    let editor = EditorViewController(session: EditorSession())
    let toolbar = EditorToolbar(editor: editor)
    for identifier in toolbar.toolbarDefaultItemIdentifiers(toolbar.toolbar) {
        let item = toolbar.toolbar(toolbar.toolbar, itemForItemIdentifier: identifier, willBeInsertedIntoToolbar: false)
        #expect(item?.view != nil || item?.image != nil || item is NSToolbarItemGroup, "\(identifier.rawValue)")
    }
}

/// Everything in the Format menu can also be reached from the controls in the window.
@MainActor
@Test func theWindowOffersTheWholeFormatMenu() throws {
    let editor = EditorViewController(session: EditorSession())
    let toolbar = EditorToolbar(editor: editor)
    let bar = FormatBar(editor: editor)
    _ = bar.view
    var offered: Set<String> = []
    for identifier in toolbar.toolbarDefaultItemIdentifiers(toolbar.toolbar) {
        let item = toolbar.toolbar(toolbar.toolbar, itemForItemIdentifier: identifier, willBeInsertedIntoToolbar: false)
        if let group = item as? NSToolbarItemGroup { offered.formUnion(group.subitems.map(\.label)) }
        if let menu = (item as? NSMenuToolbarItem)?.menu ?? (item?.view as? NSPopUpButton)?.menu {
            offered.formUnion(allItems(menu).map(\.title))
        }
    }
    func controls(_ view: NSView) -> [NSButton] { ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(controls) }
    for button in controls(bar.view) {
        #expect((button as? NSPopUpButton)?.menu != nil || button.image != nil, "\(button.title)")
        offered.formUnion((button as? NSPopUpButton)?.menu.map { allItems($0).map(\.title) } ?? [button.title])
    }
    let wanted = allItems(CommandMenus.format()).filter { !$0.isSeparatorItem && !$0.hasSubmenu }.map(\.title)
    #expect(Set(wanted).subtracting(offered).isEmpty)
}

@MainActor
@Test func choosingAFontChangesAllOfTheSelection() throws {
    let session = EditorSession(document: RichDocument(text: "one two"))
    let editor = EditorViewController(session: session), toolbar = EditorToolbar(editor: editor)
    func box(_ name: String) throws -> NSComboBox {
        let identifier = NSToolbarItem.Identifier(name)
        let item = toolbar.toolbar(toolbar.toolbar, itemForItemIdentifier: identifier, willBeInsertedIntoToolbar: false)
        return try #require(item?.view as? NSComboBox)
    }
    func choose(_ value: String, in box: NSComboBox) {
        box.stringValue = value
        box.sendAction(box.action, to: box.target)
    }
    session.perform(.select(0..<3))
    session.perform(.formatText(.fontName("Georgia")))
    session.perform(.formatText(.fontSize(20)))
    session.perform(.selectAll)
    choose("Georgia", in: try box("font"))
    choose("20", in: try box("size"))
    var expected = TextFormat()
    expected.fontName = "Georgia"
    expected.fontSize = 20
    #expect(session.document.paragraphs[0].paragraph.runs == [Run("one two", expected)])

    // The size of a heading comes from its style, and choosing the same one leaves it at that.
    session.perform(.formatText(.clear))
    session.perform(.formatParagraphs(.style(.heading1)))
    choose(try box("size").stringValue, in: try box("size"))
    #expect(session.document.paragraphs[0].paragraph.runs == [Run("one two")])
}

@MainActor
@Test func formatBarRunsCommandsAndShowsState() throws {
    let session = EditorSession(document: RichDocument(text: "one"))
    let editor = EditorViewController(session: session)
    let bar = FormatBar(editor: editor)
    _ = bar.view
    session.perform(.selectAll)
    let superscript = try #require(bar.buttons.first { $0.button.title == "Superscript" }).button
    #expect(superscript.state == .off)
    superscript.performClick(nil)
    #expect(session.isOn(.superscript))
    #expect(superscript.state == .on)
    try #require(bar.buttons.first { $0.button.title == "Clear Formatting" }).button.performClick(nil)
    #expect(!session.isOn(.superscript))
    #expect(superscript.state == .off)
}

/// The toolbar is always there and always the same, whatever an earlier version saved.
@MainActor
@Test func toolbarCannotBeChanged() {
    let toolbar = EditorToolbar(editor: EditorViewController(session: EditorSession())).toolbar
    #expect(!toolbar.allowsUserCustomization && !toolbar.allowsDisplayModeCustomization && !toolbar.autosavesConfiguration)
    let window = NSWindow()
    window.isReleasedWhenClosed = false
    window.toolbar = toolbar
    #expect(toolbar.isVisible)
}
