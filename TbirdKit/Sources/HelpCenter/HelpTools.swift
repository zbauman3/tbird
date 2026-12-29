import MCPServer

/// Lets AI apps read the articles of the Help window, so that they can help with tbird itself.
///
/// The articles are part of the app and hold nothing private, so this needs no open window and no permission.
public enum HelpTools {
    /// When to use the tools, for the instructions of the server.
    public static let instructions = """
        When the user asks how to do something in tbird, or something in it does not work as they expect, look in its help with \
        list_help_articles and read_help_article before you answer. Do not guess what tbird can do.
        """

    public static let tools = [
        Tool(
            name: "list_help_articles", title: "List Help Articles",
            description: "Lists the help articles about using tbird, with their ids and how each one begins. Works even when tbird is not open.",
            input: ["type": "object", "properties": [:], "additionalProperties": false], isReadOnly: true),
        Tool(
            name: "read_help_article", title: "Read a Help Article",
            description: "Reads a help article as Markdown. The user can find the same articles in Help > tbird Help. Works even when tbird is not open.",
            input: [
                "type": "object",
                "properties": ["article": ["type": "string", "description": "The id from list_help_articles."]],
                "required": ["article"], "additionalProperties": false,
            ], isReadOnly: true),
    ]

    /// The answer, or `nil` if the call is for another tool.
    public static func call(_ call: ToolCall) -> ToolResult? { answer(call, with: HelpArticle.all) }

    static func answer(_ call: ToolCall, with articles: [HelpArticle]) -> ToolResult? {
        switch call.name {
        case "list_help_articles":
            return ToolResult(articles.map { "\($0.id): \($0.title)\n\($0.opening)" }.joined(separator: "\n\n"))
        case "read_help_article":
            let id = call.arguments["article"]?.string
            guard let article = articles.first(where: { $0.id == id }) else {
                return .error("There is no such article. These are the ids: \(articles.map(\.id).joined(separator: ", ")).")
            }
            return ToolResult(article.markdown)
        default: return nil
        }
    }
}
