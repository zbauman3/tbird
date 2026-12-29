import AppKit
import Observation

/// Something that a key can do.
public struct KeyAction: Identifiable, Sendable {
    /// This is saved, so it has to stay the same.
    public let id: String
    /// The menus it is in, from the outside in, and then its own name.
    let path: [String]

    public init(id: String, path: [String]) {
        self.id = id
        self.path = path
    }

    /// The first menu only sorts the actions, so the name does without it.
    var title: String { (path.count > 1 ? path.dropFirst() : path[...]).joined(separator: " › ") }
}

/// Which key does what. A new one has neither at first.
struct KeyMapping: Codable, Identifiable, Equatable {
    var id = UUID()
    var press: KeyCombination?
    var action: String?
}

/// The keys that the user chose, and whether they are in use. While `isOn`, keys do not write anything: they do what they
/// are mapped to, or nothing.
///
/// This decides what a key means, and the app does it. It knows nothing about the app.
@MainActor @Observable
public final class KeyMap {
    public enum Meaning: Equatable {
        /// Runs the action with this ID.
        case action(String)
        /// It would write something, so nothing may happen.
        case nothing
        /// Whatever it does without this mode.
        case usual
    }

    /// Off whenever the app starts, so that nobody finds a keyboard that seems broken.
    public var isOn = false

    var mappings: [KeyMapping] {
        didSet { if mappings != oldValue { save() } }
    }

    @ObservationIgnored private let store: UserDefaults
    private static let setting = "KeyMappings"

    public init(store: UserDefaults = .standard) {
        self.store = store
        mappings = store.data(forKey: Self.setting).flatMap { try? JSONDecoder().decode([KeyMapping].self, from: $0) } ?? []
    }

    private func save() { store.set(try? JSONEncoder().encode(mappings), forKey: Self.setting) }

    // MARK: Meaning

    public func meaning(of event: NSEvent) -> Meaning {
        guard isOn else { return .usual }
        // A key without a character of its own starts an accent.
        guard let press = KeyCombination(event) else { return event.modifierFlags.isDisjoint(with: [.command, .control]) ? .nothing : .usual }
        return meaning(of: press)
    }

    func meaning(of press: KeyCombination) -> Meaning {
        guard isOn else { return .usual }
        if let action = mappings.first(where: { $0.press == press })?.action { return .action(action) }
        return press.writes ? .nothing : .usual
    }

    // MARK: Changes

    /// Adds a mapping, unless the keys do something already.
    @discardableResult
    public func add(_ keys: KeyCombination, action: String) -> Bool {
        guard !mappings.contains(where: { $0.press == keys }) else { return false }
        mappings.append(KeyMapping(press: keys, action: action))
        return true
    }

    /// Adds an empty mapping at the end.
    func add() -> KeyMapping.ID {
        let new = KeyMapping()
        mappings.append(new)
        return new.id
    }

    func remove(_ ids: Set<KeyMapping.ID>) { mappings.removeAll { ids.contains($0.id) } }

    /// Each key can only do one thing. Returns the mapping that has this key already, and then changes nothing.
    func set(_ press: KeyCombination, for id: KeyMapping.ID) -> KeyMapping? {
        if let other = mappings.first(where: { $0.press == press && $0.id != id }) { return other }
        if let index = mappings.firstIndex(where: { $0.id == id }) { mappings[index].press = press }
        return nil
    }

    func set(_ action: String, for id: KeyMapping.ID) {
        if let index = mappings.firstIndex(where: { $0.id == id }) { mappings[index].action = action }
    }
}

// MARK: Turning it on and off

/// Turns the mode on and off from the menu bar. It works even when no document is open.
@MainActor
public final class KeyModeMenu: NSObject, NSMenuItemValidation {
    private let map: KeyMap

    public init(map: KeyMap) { self.map = map }

    public func item() -> NSMenuItem {
        let item = NSMenuItem(title: "Shortcut Mode", action: #selector(toggle(_:)), keyEquivalent: "k")
        item.keyEquivalentModifierMask = [.command, .option]
        item.target = self
        // A menu item does not keep its target.
        item.representedObject = self
        return item
    }

    @objc func toggle(_ sender: Any?) { map.isOn.toggle() }

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = map.isOn ? .on : .off
        return true
    }
}
