/// An editing action. Menus, shortcuts, and voice all express edits as commands.
public enum EditorCommand: Equatable, Sendable {
    /// Adds text to the end of the document.
    case appendText(String)
}
