import AppKit

/// Whether the app is light, dark, or matches the rest of the Mac.
///
/// Setting `current` changes every window and is remembered. The menu and, later, voice both use it.
@MainActor
public enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let setting = "Appearance"

    public static var current: AppAppearance {
        get { EditorTextView.settings.string(forKey: setting).flatMap(AppAppearance.init) ?? .system }
        set {
            EditorTextView.settings.set(newValue.rawValue, forKey: setting)
            apply()
        }
    }

    /// Call this once at launch to restore the choice.
    public static func apply() {
        NSApplication.shared.appearance = current.appearance
    }

    var title: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` makes AppKit follow the system, including when it changes at sunset.
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Runs the View > Appearance menu. It works even when no document is open.
@MainActor
final class AppearanceMenu: NSObject, NSMenuItemValidation {
    func items() -> [NSMenuItem] {
        AppAppearance.allCases.map { choice in
            let item = NSMenuItem(title: choice.title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            return item
        }
    }

    @objc func choose(_ sender: NSMenuItem) {
        if let choice = choice(for: sender) { AppAppearance.current = choice }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = choice(for: menuItem) == .current ? .on : .off
        return true
    }

    private func choice(for item: NSMenuItem) -> AppAppearance? {
        (item.representedObject as? String).flatMap(AppAppearance.init)
    }
}
