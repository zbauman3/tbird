import AppKit
import Testing
@testable import EditorUI

@MainActor
@Test func appearanceCanBeForcedOrFollowTheSystem() throws {
    let name = "tbird-appearance-tests"
    let previous = EditorTextView.settings
    EditorTextView.settings = try #require(UserDefaults(suiteName: name))
    defer {
        EditorTextView.settings.removePersistentDomain(forName: name)
        EditorTextView.settings = previous
        NSApplication.shared.appearance = nil
    }
    #expect(AppAppearance.current == .system)
    let menu = AppearanceMenu()
    let items = menu.items()
    #expect(items.map(\.title) == ["Match System", "Light", "Dark"])
    for (item, expected) in zip(items, [nil, .aqua, .darkAqua] as [NSAppearance.Name?]) {
        menu.choose(item)
        #expect(NSApplication.shared.appearance?.name == expected)
        for other in items {
            #expect(menu.validateMenuItem(other))
            #expect((other.state == .on) == (other === item))
        }
    }
    // The last choice comes back at the next launch.
    NSApplication.shared.appearance = nil
    AppAppearance.apply()
    #expect(NSApplication.shared.appearance?.name == .darkAqua)
}
