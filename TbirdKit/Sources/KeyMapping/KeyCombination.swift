import AppKit

/// A key with the modifier keys that are held down, such as Command-J or just J.
public struct KeyCombination: Codable, Hashable, Sendable {
    /// What the key types without any modifier keys, on the user's own keyboard layout.
    let key: String
    private let flags: UInt

    /// Caps Lock and the like do not make a different key press.
    private static let counted: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    public init(_ key: String, _ modifiers: NSEvent.ModifierFlags = []) {
        self.key = key.lowercased()
        flags = modifiers.intersection(Self.counted).rawValue
    }

    /// `nil` for keys that type nothing by themselves, such as accents.
    init?(_ event: NSEvent) {
        guard let key = event.characters(byApplyingModifiers: []), !key.isEmpty else { return nil }
        self.init(key, event.modifierFlags)
    }

    var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: flags) }

    /// Whether it would normally write something. The arrows, Return, Tab, and Delete do not count.
    var writes: Bool {
        guard modifiers.isDisjoint(with: [.command, .control]), let first = key.unicodeScalars.first else { return false }
        // Keys such as the arrows and F5 have characters of their own, from F700 to F8FF.
        return first.properties.generalCategory != .control && !(0xF700...0xF8FF).contains(first.value)
    }

    // MARK: Names

    private static let modifierNames: [(flag: NSEvent.ModifierFlags, symbol: String, name: String)] = [
        (.control, "⌃", "Control"), (.option, "⌥", "Option"), (.shift, "⇧", "Shift"), (.command, "⌘", "Command"),
    ]
    private static let keyNames: [String: (symbol: String, name: String)] = [
        " ": ("Space", "Space"), "\r": ("↩", "Return"), "\u{3}": ("⌅", "Enter"), "\t": ("⇥", "Tab"), "\u{1B}": ("⎋", "Escape"),
        "\u{7F}": ("⌫", "Delete"), "\u{F728}": ("⌦", "Forward Delete"),
        "\u{F700}": ("↑", "Up Arrow"), "\u{F701}": ("↓", "Down Arrow"), "\u{F702}": ("←", "Left Arrow"), "\u{F703}": ("→", "Right Arrow"),
        "\u{F729}": ("↖", "Home"), "\u{F72B}": ("↘", "End"), "\u{F72C}": ("⇞", "Page Up"), "\u{F72D}": ("⇟", "Page Down"),
    ]

    private var keyName: (symbol: String, name: String) {
        if let known = Self.keyNames[key] { return known }
        // F1 to F35.
        if let value = key.unicodeScalars.first?.value, (0xF704...0xF726).contains(value) { return ("F\(value - 0xF703)", "F\(value - 0xF703)") }
        return (key.uppercased(), key.uppercased())
    }

    /// As menus show it, such as "⇧⌘J".
    public var symbols: String {
        Self.modifierNames.filter { modifiers.contains($0.flag) }.map(\.symbol).joined() + keyName.symbol
    }

    /// As VoiceOver says it, such as "Shift-Command-J".
    public var name: String {
        (Self.modifierNames.filter { modifiers.contains($0.flag) }.map(\.name) + [keyName.name]).joined(separator: "-")
    }
}

extension NSMenu {
    /// The item that a key press normally chooses. It misses symbols that need Shift, because menus name the symbol, and
    /// which key that is depends on the keyboard.
    func item(for press: KeyCombination) -> NSMenuItem? {
        for item in items {
            if let found = item.submenu?.item(for: press) { return found }
            let key = item.keyEquivalent
            guard !key.isEmpty, !item.isHidden else { continue }
            // An uppercase letter means Shift, whether or not Shift is in the mask.
            let shift: NSEvent.ModifierFlags = key != key.lowercased() ? .shift : []
            if KeyCombination(key, item.keyEquivalentModifierMask.union(shift)) == press { return item }
        }
        return nil
    }
}
