import AppKit
import SwiftUI
import Testing
@testable import KeyMapping

private let command = NSEvent.ModifierFlags.command, down = "\u{F701}"

@MainActor
private func key(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false) throws -> NSEvent {
    try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: isRepeat, keyCode: code
    ))
}

@Test func keysAreNamedLikeInMenus() {
    #expect(KeyCombination("j", command).symbols == "⌘J")
    #expect(KeyCombination("j", [.command, .shift, .option, .control]).symbols == "⌃⌥⇧⌘J")
    #expect(KeyCombination("j", [.command, .shift]).name == "Shift-Command-J")
    #expect(KeyCombination(down, [.option, .function, .numericPad]).symbols == "⌥↓")
    #expect(KeyCombination("\u{F704}").symbols == "F1" && KeyCombination(" ").symbols == "Space")
    // Caps Lock makes no difference.
    #expect(KeyCombination("J", [.command, .capsLock]) == KeyCombination("j", command))
}

@Test func onlyKeysThatWriteCount() {
    for key in ["a", "7", ".", " ", "é", "и"] { #expect(KeyCombination(key).writes && KeyCombination(key, .shift).writes && KeyCombination(key, .option).writes) }
    for key in ["\r", "\t", "\u{7F}", "\u{1B}", down, "\u{F708}"] { #expect(!KeyCombination(key).writes) }
    #expect(!KeyCombination("a", command).writes && !KeyCombination("a", .control).writes)
}

/// One at a time, because they share a place to save.
@MainActor @Suite(.serialized)
struct KeyMapTests {
    private let store: UserDefaults
    private let map: KeyMap

    init() throws {
        store = try #require(UserDefaults(suiteName: "KeyMapTests"))
        store.removePersistentDomain(forName: "KeyMapTests")
        map = KeyMap(store: store)
    }

    private func add(_ press: KeyCombination, _ action: String) {
        let id = map.add()
        #expect(map.set(press, for: id) == nil)
        map.set(action, for: id)
    }

    @Test func keysOnlyRunActionsWhileItIsOn() throws {
        add(KeyCombination("b"), "Bold")
        add(KeyCombination("s", command), "Strikethrough")
        #expect(!map.isOn && map.meaning(of: KeyCombination("b")) == .usual && map.meaning(of: KeyCombination("s", command)) == .usual)
        map.isOn = true
        #expect(map.meaning(of: KeyCombination("b")) == .action("Bold"))
        #expect(map.meaning(of: KeyCombination("s", command)) == .action("Strikethrough"))
        #expect(map.meaning(of: KeyCombination("s")) == .nothing && map.meaning(of: KeyCombination("b", .shift)) == .nothing)
        // Everything else works as always.
        #expect(map.meaning(of: KeyCombination("c", command)) == .usual && map.meaning(of: KeyCombination(down)) == .usual)
        #expect(try map.meaning(of: key("b", code: 11)) == .action("Bold"))
        #expect(try map.meaning(of: key("å", code: 0, .option)) == .nothing)
    }

    @Test func unfinishedMappingsDoNothing() {
        #expect(map.set(KeyCombination("b"), for: map.add()) == nil)
        _ = map.add()
        map.isOn = true
        #expect(map.meaning(of: KeyCombination("b")) == .nothing)
    }

    @Test func eachKeyDoesOneThing() {
        add(KeyCombination("b"), "Bold")
        let other = map.add()
        #expect(map.set(KeyCombination("b"), for: other)?.action == "Bold")
        #expect(map.mappings.last?.press == nil)
        // Choosing the same keys again is fine.
        #expect(map.set(KeyCombination("b"), for: map.mappings[0].id) == nil)
        map.remove([map.mappings[0].id])
        #expect(map.set(KeyCombination("b"), for: other) == nil)
    }

    @Test func mappingsAreRememberedButTheModeIsNot() {
        add(KeyCombination("j", command), "Bold")
        map.isOn = true
        let next = KeyMap(store: store)
        #expect(next.mappings == map.mappings && !next.isOn)
    }

    @Test func theMenuItemTurnsItOn() {
        let menu = KeyModeMenu(map: map), item = menu.item()
        _ = menu.validateMenuItem(item)
        #expect(item.state == .off)
        menu.toggle(nil)
        _ = menu.validateMenuItem(item)
        #expect(map.isOn && item.state == .on)
    }

    @Test func theRecorderTakesOneKey() throws {
        let recorder = KeyRecorder(), id = UUID()
        var taken: [KeyCombination] = []
        recorder.start(for: id) { taken.append($0) }
        #expect(recorder.target == id)
        #expect(try recorder.take(key("s", code: 1, .command)))
        #expect(taken == [KeyCombination("s", command)] && recorder.target == nil)
        // Escape gives up.
        recorder.start(for: id) { taken.append($0) }
        #expect(try recorder.take(key("\u{1B}", code: 53)))
        #expect(taken.count == 1 && recorder.target == nil)
    }
}

@MainActor
@Test func theMenuItemWithTheSameKeysIsFound() {
    let menu = NSMenu(), file = NSMenuItem(title: "File", action: nil, keyEquivalent: ""), save = NSMenuItem(title: "Save", action: nil, keyEquivalent: "s")
    let colors = NSMenuItem(title: "Colors", action: nil, keyEquivalent: "C")
    file.submenu = NSMenu()
    file.submenu?.items = [save, colors]
    menu.items = [file]
    #expect(menu.item(for: KeyCombination("s", command)) === save && menu.item(for: KeyCombination("s")) == nil)
    #expect(menu.item(for: KeyCombination("c", [.command, .shift])) === colors && menu.item(for: KeyCombination("c", command)) == nil)
}

@Test func actionsAreSortedIntoMenus() {
    let actions = [["Edit", "Undo"], ["Format", "Font", "Bold"], ["Format", "Font", "Italic"], ["Format", "Clear"], ["Leave"]]
        .map { KeyAction(id: $0.joined(separator: "/"), path: $0) }
    #expect(actions.map(\.title) == ["Undo", "Font › Bold", "Font › Italic", "Clear", "Leave"])
    let top = KeyActionPart.parts(of: actions[...], depth: 0)
    #expect(top.map(\.title) == ["Edit", "Format", "Leave"] && top.map { $0.action != nil } == [false, false, true])
    let format = KeyActionPart.parts(of: top[1].actions, depth: 1)
    #expect(format.map(\.title) == ["Font", "Clear"] && format[0].actions.count == 2)
}
