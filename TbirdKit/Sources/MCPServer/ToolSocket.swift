import Foundation
import Synchronization

/// Carries tool calls from a helper process to the running app, over a socket that is a file.
///
/// AI apps start their own copy of a server, but only the running app has the open documents. So
/// the copy is a small helper, and passes each call on. Whoever can open the file can use the tools:
/// keep it in a private place, such as the container of a sandboxed app.
///
/// Each call is one connection, with one line of JSON in each direction.
public final class ToolHost: Sendable {
    private let path: String
    private let call: @Sendable (ToolCall) async -> ToolResult
    private let listener = Mutex<(any DispatchSourceRead)?>(nil)

    public init(at url: URL, call: @escaping @Sendable (ToolCall) async -> ToolResult) {
        path = url.path(percentEncoded: false)
        self.call = call
    }

    public func start() throws {
        stop()
        // A socket that is left from a crash would be in the way.
        unlink(path)
        let socket = try Socket.open()
        do {
            try Socket.withAddress(path) { try Socket.check(bind(socket, $0, $1)) }
            chmod(path, 0o600)
            try Socket.check(listen(socket, 8))
        } catch {
            close(socket)
            throw error
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .global(qos: .userInitiated))
        source.setEventHandler { [call] in
            let connection = accept(socket, nil, nil)
            guard connection >= 0 else { return }
            // Reading waits for the other side, so it gets a thread of its own.
            Thread.detachNewThread { Self.serve(connection, call) }
        }
        source.setCancelHandler { close(socket) }
        source.resume()
        listener.withLock { $0 = source }
    }

    public func stop() {
        listener.withLock {
            guard let source = $0 else { return }
            source.cancel()
            unlink(path)
            $0 = nil
        }
    }

    deinit { stop() }

    private static func serve(_ connection: Int32, _ call: @escaping @Sendable (ToolCall) async -> ToolResult) {
        var user = uid_t(), group = gid_t()
        guard getpeereid(connection, &user, &group) == 0, user == getuid(), (try? Socket.prepare(connection, timeout: 10)) != nil,
              let line = try? Socket.readLine(from: connection), let request = try? JSONDecoder().decode(ToolCall.self, from: line)
        else { return _ = close(connection) }
        Task {
            let result = await call(request)
            if let data = try? JSONEncoder().encode(result) { try? Socket.write(data, to: connection) }
            close(connection)
        }
    }
}

/// The other side of `ToolHost`, for the helper process.
public enum ToolRelay {
    /// Throws if nobody listens there. `timeout` is in seconds.
    public static func send(_ call: ToolCall, to url: URL, timeout: Int = 60) throws -> ToolResult {
        let socket = try Socket.open()
        defer { close(socket) }
        try Socket.prepare(socket, timeout: timeout)
        try Socket.withAddress(url.path(percentEncoded: false)) { try Socket.check(connect(socket, $0, $1)) }
        try Socket.write(JSONEncoder().encode(call), to: socket)
        return try JSONDecoder().decode(ToolResult.self, from: Socket.readLine(from: socket))
    }
}

private enum Socket {
    static func open() throws -> Int32 {
        let socket = socket(AF_UNIX, SOCK_STREAM, 0)
        try check(socket)
        return socket
    }

    static func check(_ result: Int32) throws {
        if result < 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    static func prepare(_ socket: Int32, timeout: Int) throws {
        var limit = timeval(tv_sec: timeout, tv_usec: 0), on: Int32 = 1
        try check(setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)))
        try check(setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)))
        // Without this, the whole process ends when the other side goes away.
        try check(setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)))
    }

    static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) throws -> Void) throws {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        try withUnsafePointer(to: &address) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { try body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func write(_ data: Data, to socket: Int32) throws {
        let bytes = Array(data) + [UInt8(ascii: "\n")]
        var start = 0
        while start < bytes.count {
            let count = bytes[start...].withUnsafeBytes { send(socket, $0.baseAddress, $0.count, 0) }
            if count < 0, errno == EINTR { continue }
            try check(Int32(count < 0 ? -1 : 0))
            start += count
        }
    }

    static func readLine(from socket: Int32) throws -> Data {
        var result = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = recv(socket, &buffer, buffer.count, 0)
            if count < 0, errno == EINTR { continue }
            try check(Int32(count < 0 ? -1 : 0))
            guard count > 0 else { throw POSIXError(.ECONNRESET) }
            // JSON never has a line break inside, so the first one is the end.
            if let end = buffer[..<count].firstIndex(of: UInt8(ascii: "\n")) { return result + buffer[..<end] }
            result += buffer[..<count]
        }
    }
}
