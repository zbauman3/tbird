/// The content of a document, independent of any UI.
public struct EditorContent: Equatable, Sendable {
    public var text: String

    public init(text: String = "") {
        self.text = text
    }

    /// Applies a command to the content.
    public mutating func perform(_ command: EditorCommand) {
        switch command {
        case .appendText(let newText):
            text += newText
        }
    }
}
