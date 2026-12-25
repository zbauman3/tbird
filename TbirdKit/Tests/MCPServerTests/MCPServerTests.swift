import Foundation
import Testing
@testable import MCPServer

@Suite struct MCPServerTests {
    private let server = MCPServer(
        name: "test", version: "1", instructions: "Be nice.",
        tools: [Tool(name: "echo", title: "Echo", description: "Repeats", input: ["type": "object"], isReadOnly: true)]
    ) { call in
        ToolResult(call.arguments["text"]?.string ?? "nothing", isError: call.arguments["fail"]?.bool == true)
    }

    private func ask(_ method: String, _ parameters: JSON? = nil) async throws -> JSON {
        var message: [String: JSON] = ["jsonrpc": "2.0", "id": 7, "method": .string(method)]
        message["params"] = parameters
        let answer = try #require(await server.answer(to: JSON.object(message).data))
        #expect(!answer.contains(UInt8(ascii: "\n")))
        let json = try JSONDecoder().decode(JSON.self, from: answer)
        #expect(json["id"] == 7)
        return json
    }

    private func modern(_ parameters: [String: JSON] = [:], version: String = "2026-07-28") -> JSON {
        var parameters = parameters
        parameters["_meta"] = ["io.modelcontextprotocol/protocolVersion": .string(version), "io.modelcontextprotocol/clientCapabilities": [:]]
        return .object(parameters)
    }

    @Test func olderAppsStartWithAHandshake() async throws {
        let known = try await ask("initialize", ["protocolVersion": "2025-06-18", "capabilities": [:]])
        #expect(known["result"]?["protocolVersion"] == "2025-06-18")
        #expect(known["result"]?["instructions"] == "Be nice.")
        let unknown = try await ask("initialize", ["protocolVersion": "2030-01-01"])
        #expect(unknown["result"]?["protocolVersion"] == "2025-11-25")
        #expect(try await ask("ping")["result"] == [:])
        let result = try await ask("tools/call", ["name": "echo", "arguments": ["text": "a\nb"]])["result"]
        #expect(result == ["content": [["type": "text", "text": "a\nb"]], "isError": false])
        let message = JSON.object(["jsonrpc": "2.0", "method": "notifications/initialized"]).data
        #expect(await server.answer(to: message) == nil)
    }

    @Test func newerAppsSendEverythingWithEachRequest() async throws {
        let found = try await ask("server/discover", modern())["result"]
        #expect(found?["supportedVersions"] == ["2026-07-28"])
        #expect(found?["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"] == "test")
        let list = try await ask("tools/list", modern())["result"]
        #expect(list?["resultType"] == "complete" && list?["ttlMs"] == 0 && list?["cacheScope"] == "private")
        guard case .array(let tools) = list?["tools"] else { return #expect(Bool(false)) }
        #expect(tools.count == 1 && tools[0]["annotations"]?["readOnlyHint"] == true)
        let failed = try await ask("tools/call", modern(["name": "echo", "arguments": ["fail": true]]))["result"]
        #expect(failed?["isError"] == true)
        let old = try await ask("tools/list", modern(version: "1900-01-01"))["error"]
        #expect(old?["code"] == -32022 && old?["data"]?["supported"] == ["2026-07-28"])
    }

    @Test func badMessagesGetErrors() async throws {
        #expect(try await ask("nope")["error"]?["code"] == -32601)
        #expect(try await ask("tools/call", ["name": "nope"])["error"]?["code"] == -32602)
        #expect(try await ask("tools/list", ["_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28"]])["error"]?["code"] == -32602)
        for (text, code) in [("{", -32700), ("[]", -32600), ("{\"id\":1}", -32600)] {
            let answer = try #require(await server.answer(to: Data(text.utf8)))
            #expect(try JSONDecoder().decode(JSON.self, from: answer)["error"]?["code"]?.int == code)
        }
    }
}

@Suite struct ToolSocketTests {
    private let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString.prefix(8)).sock")

    @Test func callsReachTheHost() async throws {
        let long = String(repeating: "é👍 line\n", count: 50_000)
        let host = ToolHost(at: url) { ToolResult($0.name, $0.arguments["text"]?.string ?? "") }
        #expect(throws: (any Error).self) { try ToolRelay.send(ToolCall("early"), to: url) }
        try host.start()
        let url = url
        let results = try await withThrowingTaskGroup(of: ToolResult.self) { group in
            for index in 0..<6 { group.addTask { try ToolRelay.send(ToolCall("\(index)", ["text": .string(long)]), to: url, timeout: 20) } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(Set(results.map { $0.texts[0] }).count == 6)
        #expect(results.allSatisfy { $0.texts[1] == long })
        try host.start()
        #expect(try ToolRelay.send(ToolCall("again"), to: url).texts[0] == "again")
        host.stop()
        #expect(throws: (any Error).self) { try ToolRelay.send(ToolCall("late"), to: url) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func longPathsAreRefused() {
        let host = ToolHost(at: URL(filePath: "/tmp/" + String(repeating: "x", count: 200))) { _ in ToolResult() }
        #expect(throws: POSIXError(.ENAMETOOLONG)) { try host.start() }
    }
}
