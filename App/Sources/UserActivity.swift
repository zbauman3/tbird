import IOKit.pwr_mgt

/// Tells macOS that someone is using the Mac, as a key press does. Without it, the display would go to sleep
/// while they dictate without touching anything. The user's own setting for the display still applies.
@MainActor
final class UserActivity {
    static let shared = UserActivity()

    private var assertion = IOPMAssertionID(0)
    private var last: ContinuousClock.Instant?

    /// Can be called as often as needed.
    func declare() {
        if let last, .now - last < .seconds(10) { return }
        last = .now
        IOPMAssertionDeclareUserActivity("Dictating" as CFString, kIOPMUserActiveLocal, &assertion)
    }
}
