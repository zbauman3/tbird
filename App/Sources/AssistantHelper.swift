import DocumentTools
import Foundation
import HelpCenter
import MCPServer

/// The part of tbird that AI apps start themselves. It speaks MCP with them, and passes each tool call
/// on to the running app. Both are the same program in the same sandbox, so nothing else can get at
/// the socket between them, and no port or password is needed. It answers questions about help itself, so that
/// they work without the app.
@MainActor
enum AssistantHelper {
    static let argument = "--assistant-tools"
    static let socket = URL.temporaryDirectory.appending(path: "assistant.sock")

    static func run() -> Never {
        let format = Formats.assistant.title, socket = socket
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let server = MCPServer(
            name: "tbird", version: version, instructions: DocumentTools.instructions(format: format) + " " + HelpTools.instructions,
            tools: DocumentTools.tools(format: format) + HelpTools.tools
        ) { call in
            if let answer = HelpTools.call(call) { return answer }
            do {
                return try ToolRelay.send(call, to: socket)
            } catch POSIXError.ENOENT, POSIXError.ECONNREFUSED {
                return .error("tbird is not open, or does not allow this. Ask the user to open tbird, and to turn on tbird > AI Access > Let AI Apps Use Open Documents.")
            } catch {
                return .error("tbird did not answer. It may be busy, or show a question that needs an answer first. Check the document before you try again.")
            }
        }
        Task.detached {
            await server.runOnStandardInput()
            exit(0)
        }
        dispatchMain()
    }
}
