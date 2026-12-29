import AppKit
import SwiftUI
import Testing
@testable import SettingsWindow

@MainActor
private func panes() -> [SettingsPane] {
    [
        SettingsPane(id: "one", title: "One", symbol: "1.circle") { Color.clear.frame(width: 400, height: 150) },
        SettingsPane(id: "two", title: "Two", symbol: "2.circle") { Color.clear.frame(width: 500, height: 300) },
    ]
}

@MainActor
@Test func theMenuItemIsTheUsualOne() {
    let item = SettingsWindow(panes: panes()).menuItem()
    #expect(item.title == "Settings…" && item.keyEquivalent == "," && item.keyEquivalentModifierMask == .command)
}

@MainActor
@Test func theHelpButtonMakesRoomForItself() throws {
    let name = "SettingsHelpTests", store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let pane = SettingsPane(id: "one", title: "One", symbol: "1.circle", showHelp: {}) { Color.clear.frame(width: 400, height: 150) }
    let window = SettingsWindow(panes: [pane], store: store).makeWindow()
    window.orderFront(nil)
    defer { window.close() }
    window.layoutIfNeeded()
    #expect(window.contentLayoutRect.width == 400 && window.contentLayoutRect.height > 180)
}

@MainActor
@Test func theWindowFitsThePageAndRemembersIt() throws {
    let name = "SettingsWindowTests", store = try #require(UserDefaults(suiteName: name))
    store.removePersistentDomain(forName: name)
    defer { store.removePersistentDomain(forName: name) }

    let window = SettingsWindow(panes: panes(), store: store).makeWindow()
    let tabs = try #require(window.contentViewController as? SettingsTabs)
    window.orderFront(nil)
    window.layoutIfNeeded()
    #expect(window.title == "One" && window.contentLayoutRect.size == NSSize(width: 400, height: 150))
    let top = window.frame.maxY
    tabs.selectedTabViewItemIndex = 1
    window.layoutIfNeeded()
    #expect(window.title == "Two" && window.contentLayoutRect.size == NSSize(width: 500, height: 300))
    #expect(window.frame.maxY == top)
    #expect(!window.styleMask.contains(.resizable) && !window.styleMask.contains(.miniaturizable))
    window.close()

    let next = SettingsWindow(panes: panes(), store: store).makeWindow()
    #expect((next.contentViewController as? SettingsTabs)?.selectedTabViewItemIndex == 1)
}
