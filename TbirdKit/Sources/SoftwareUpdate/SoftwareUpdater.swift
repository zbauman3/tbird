import AppKit
import Sparkle

/// Looks for new versions of the app that contains it, and installs them. Sparkle does the work and shows its own
/// windows. Knows nothing about tbird.
///
/// The app's Info.plist needs `SUFeedURL`, the address of the list of versions, and `SUPublicEDKey`, the public half of
/// the key that updates are signed with. Sparkle's website explains the other keys.
@MainActor
public final class SoftwareUpdater: NSObject {
    private let report: (any Error) -> Void
    private var controller: SPUStandardUpdaterController?

    /// `nil` if the app does not say where to look. Builds for development should not, because a published version
    /// would replace them. `report` hears about everything that went wrong, also when nobody asked for an update.
    public init?(bundle: Bundle = .main, report: @escaping (any Error) -> Void = { _ in }) {
        guard Self.hasFeed(bundle.infoDictionary ?? [:]) else { return nil }
        self.report = report
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    static func hasFeed(_ info: [String: Any]) -> Bool {
        (info["SUFeedURL"] as? String).flatMap(URL.init(string:))?.scheme == "https"
    }

    /// "Check for Updates…", which is dimmed while an update is already in progress. Goes below the About item. Keep the
    /// updater for as long as the menu.
    public func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        item.target = controller
        return item
    }
}

extension SoftwareUpdater: SPUUpdaterDelegate {
    public func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        if Self.isProblem(error as NSError) { report(error) }
    }

    /// Being up to date, and changing one's mind, also arrive as errors.
    static func isProblem(_ error: NSError) -> Bool {
        let harmless: [SUError] = [.noUpdateError, .installationCanceledError, .installationAuthorizeLaterError]
        return error.domain != SUSparkleErrorDomain || !harmless.contains { Int($0.rawValue) == error.code }
    }
}
