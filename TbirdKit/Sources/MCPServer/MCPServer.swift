import Foundation

/// Offers tools to AI apps with the Model Context Protocol (MCP).
///
/// It speaks the revision of 2026-07-28, where every request stands alone, and the ones before it,
/// which start with `initialize`. It only offers tools. https://modelcontextprotocol.io has the rules.
public struct MCPServer: Sendable {
    static let current = "2026-07-28"
    static let older = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let prefix = "io.modelcontextprotocol/"

    private let name: String, version: String, instructions: String
    private let tools: [Tool]
    private let call: @Sendable (ToolCall) async -> ToolResult

    /// `instructions` tell the model what the tools are for as a whole.
    public init(name: String, version: String, instructions: String, tools: [Tool], call: @escaping @Sendable (ToolCall) async -> ToolResult) {
        self.name = name
        self.version = version
        self.instructions = instructions
        self.tools = tools
        self.call = call
    }

    /// Reads requests from standard input and answers on standard output, one per line, until the
    /// AI app closes the input. Nothing else may print to standard output meanwhile.
    public func runOnStandardInput() async {
        while let line = readLine() {
            guard let answer = await answer(to: Data(line.utf8)) else { continue }
            FileHandle.standardOutput.write(answer + Data("\n".utf8))
        }
    }

    /// The answer to one message, or `nil` if it needs none.
    func answer(to message: Data) async -> Data? {
        guard let message = try? JSONDecoder().decode(JSON.self, from: message) else {
            return Self.error(.null, Failure(-32700, "This is not JSON")).data
        }
        guard case .object(let fields) = message, let method = message["method"]?.string else {
            // Answers are not expected, because this never asks anything.
            if message["result"] != nil || message["error"] != nil { return nil }
            return Self.error(message["id"] ?? .null, Failure(-32600, "This is not a request")).data
        }
        guard let id = fields["id"] else { return nil }
        do {
            return JSON.object(["jsonrpc": "2.0", "id": id, "result": try await result(of: method, message["params"] ?? [:])]).data
        } catch {
            return Self.error(id, error).data
        }
    }

    private func result(of method: String, _ parameters: JSON) async throws(Failure) -> JSON {
        let version = parameters["_meta"]?[Self.prefix + "protocolVersion"]?.string
        if let version {
            guard version == Self.current else {
                throw Failure(-32022, "Unsupported protocol version", ["supported": [.string(Self.current)], "requested": .string(version)])
            }
            guard case .object = parameters["_meta"]?[Self.prefix + "clientCapabilities"] else {
                throw Failure(-32602, "_meta has to name the capabilities of the client")
            }
        }
        var result: [String: JSON], canBeKept = false
        switch method {
        case "initialize" where version == nil:
            let wanted = parameters["protocolVersion"]?.string ?? ""
            result = [
                "protocolVersion": .string(Self.older.contains(wanted) ? wanted : Self.older[0]),
                "capabilities": ["tools": [:]], "serverInfo": info, "instructions": .string(instructions),
            ]
        case "ping" where version == nil: result = [:]
        case "server/discover" where version != nil:
            result = ["supportedVersions": [.string(Self.current)], "capabilities": ["tools": [:]], "instructions": .string(instructions)]
            canBeKept = true
        case "tools/list":
            result = ["tools": .array(tools.map(Self.description))]
            canBeKept = true
        case "tools/call":
            guard let name = parameters["name"]?.string, tools.contains(where: { $0.name == name }) else {
                throw Failure(-32602, "Unknown tool")
            }
            var arguments: [String: JSON] = [:]
            if case .object(let values) = parameters["arguments"] { arguments = values }
            let answer = await call(ToolCall(name, arguments))
            result = ["content": .array(answer.texts.map { ["type": "text", "text": .string($0)] }), "isError": .bool(answer.isError)]
        default: throw Failure(-32601, "Unknown method: \(method)")
        }
        guard version != nil else { return .object(result) }
        result["resultType"] = "complete"
        result["_meta"] = .object([Self.prefix + "serverInfo": info])
        if canBeKept {
            // The app may be replaced with a newer one at any time.
            result["ttlMs"] = 0
            result["cacheScope"] = "private"
        }
        return .object(result)
    }

    private var info: JSON { ["name": .string(name), "version": .string(version)] }

    private static func description(of tool: Tool) -> JSON {
        [
            "name": .string(tool.name), "title": .string(tool.title), "description": .string(tool.description), "inputSchema": tool.input,
            "annotations": ["readOnlyHint": .bool(tool.isReadOnly), "openWorldHint": false],
        ]
    }

    private struct Failure: Error {
        let code: Int, message: String, data: JSON?

        init(_ code: Int, _ message: String, _ data: JSON? = nil) {
            self.code = code
            self.message = message
            self.data = data
        }
    }

    private static func error(_ id: JSON, _ failure: Failure) -> JSON {
        var error: [String: JSON] = ["code": .number(Double(failure.code)), "message": .string(failure.message)]
        error["data"] = failure.data
        return ["jsonrpc": "2.0", "id": id, "error": .object(error)]
    }
}
