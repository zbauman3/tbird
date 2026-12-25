/// Something an AI app can ask for.
public struct Tool: Sendable {
    public let name: String
    /// For people, who may be asked to allow it.
    public let title: String
    /// For the model, which decides by this when and how to use the tool.
    public let description: String
    /// A JSON Schema of the arguments.
    public let input: JSON
    /// Whether it leaves everything as it is. AI apps may ask less often before they use such tools.
    public let isReadOnly: Bool

    public init(name: String, title: String, description: String, input: JSON, isReadOnly: Bool) {
        self.name = name
        self.title = title
        self.description = description
        self.input = input
        self.isReadOnly = isReadOnly
    }
}

public struct ToolCall: Codable, Hashable, Sendable {
    public var name: String
    public var arguments: [String: JSON]

    public init(_ name: String, _ arguments: [String: JSON] = [:]) {
        self.name = name
        self.arguments = arguments
    }
}

public struct ToolResult: Codable, Hashable, Sendable {
    /// Each one is a separate piece, so that a document does not mix with remarks about it.
    public var texts: [String]
    /// The model sees the text of an error, and can try something else.
    public var isError: Bool

    public init(_ texts: String..., isError: Bool = false) {
        self.texts = texts
        self.isError = isError
    }

    public static func error(_ text: String) -> ToolResult { ToolResult(text, isError: true) }
}
