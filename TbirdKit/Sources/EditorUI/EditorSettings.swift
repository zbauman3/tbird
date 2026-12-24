import Foundation

/// Where the editor keeps the user's choices, such as zoom, appearance, and writing help.
@MainActor
enum EditorSettings {
    /// Tests put their own here, so that they never change the user's.
    static var store = UserDefaults.standard
}
