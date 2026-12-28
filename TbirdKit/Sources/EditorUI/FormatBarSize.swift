import AppKit
import BarControls
import Observation

/// How big the controls of the format bar are. The names are saved, so do not change them.
enum FormatBarSize: String, CaseIterable {
    case small, medium, large, extraLarge, huge

    static let standard = small

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        case .huge: "Huge"
        }
    }

    /// Each step is a bit bigger than the one before, because the same few points show less on a big button.
    var scale: BarScale {
        switch self {
        case .small: BarScale(height: 24)
        case .medium: BarScale(height: 28)
        case .large: BarScale(height: 32)
        case .extraLarge: BarScale(height: 38)
        case .huge: BarScale(height: 44)
        }
    }
}

/// The size that the user chose. Every open window follows it, and it is remembered.
@MainActor @Observable
final class FormatBarSizeSetting {
    static let shared = FormatBarSizeSetting()
    private static let key = "FormatBarSize"

    @ObservationIgnored private let store: () -> UserDefaults

    init(store: @autoclosure @escaping () -> UserDefaults = EditorSettings.store) { self.store = store }

    /// Always what is saved, so there is no second copy that could differ. Something unknown, such as from a later
    /// version, counts as the standard size.
    var size: FormatBarSize {
        get {
            access(keyPath: \.size)
            return store().string(forKey: Self.key).flatMap(FormatBarSize.init) ?? .standard
        }
        set {
            guard newValue != size else { return }
            withMutation(keyPath: \.size) { store().set(newValue.rawValue, forKey: Self.key) }
        }
    }
}

/// Runs the View > Button Size menu. It works even when no document is open.
@MainActor
final class FormatBarSizeMenu: NSObject, NSMenuItemValidation {
    private let setting: FormatBarSizeSetting

    init(setting: FormatBarSizeSetting = .shared) { self.setting = setting }

    func items() -> [NSMenuItem] {
        FormatBarSize.allCases.map { size in
            let item = NSMenuItem(title: size.title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = size.rawValue
            return item
        }
    }

    @objc func choose(_ sender: NSMenuItem) {
        if let size = size(for: sender) { setting.size = size }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = size(for: menuItem) == setting.size ? .on : .off
        return true
    }

    private func size(for item: NSMenuItem) -> FormatBarSize? {
        (item.representedObject as? String).flatMap(FormatBarSize.init)
    }
}
