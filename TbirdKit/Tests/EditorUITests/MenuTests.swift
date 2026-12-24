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
        if [.toggleSidebar, .sidebarTrackingSeparator].contains(identifier) { continue }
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
@Test func formatBarRunsCommandsAndShowsState() throws {
    let session = EditorSession(document: RichDocument(text: "one"))
    let editor = EditorViewController(session: session)
    let bar = FormatBar(editor: editor)
    _ = bar.view
    session.perform(.selectAll)
    let smallCaps = try #require(bar.buttons.first { $0.button.title == "Small Caps" }).button
    #expect(smallCaps.state == .off)
    smallCaps.performClick(nil)
    #expect(session.isOn(.smallCaps))
    #expect(smallCaps.state == .on)
    session.perform(.formatText(.fontWeight(.light)))
    #expect(bar.menus.first?.titleOfSelectedItem == "Light")
    try #require(bar.buttons.first { $0.button.title == "Clear Formatting" }).button.performClick(nil)
    #expect(!session.isOn(.smallCaps))
    #expect(smallCaps.state == .off)
}

@MainActor
@Test func formatBarHidesWithTheToolbar() async throws {
    let controller = DocumentViewController(session: EditorSession())
    let toolbar = EditorToolbar(editor: controller.editor)
    toolbar.toolbar.autosavesConfiguration = false
    let window = NSWindow(contentViewController: controller)
    window.toolbar = toolbar.toolbar
    window.setContentSize(NSSize(width: 1120, height: 720))
    window.orderBack(nil)
    defer { window.close() }
    let bar = try #require(controller.splitViewItems.last?.topAlignedAccessoryViewControllers.first)
    for isVisible in [false, true, false, true] {
        toolbar.toolbar.isVisible = isVisible
        window.update()
        try await Task.sleep(for: .milliseconds(300))
        window.update()
        #expect(bar.isHidden == !isVisible)
    }
}
