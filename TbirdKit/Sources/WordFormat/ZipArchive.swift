import Compression
import Foundation

/// Just enough of the ZIP format for Word files, which are ZIP archives of XML.
struct ZipArchive {
    enum Failure: Error { case damaged }

    private struct Entry {
        let method: Int, compressedSize: Int, size: Int, offset: Int
    }

    /// Stops a small damaged or hostile file from using all the memory.
    static let maximumEntrySize = 256 << 20

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]

    init(_ data: Data) throws {
        bytes = [UInt8](data)
        // The directory is at the end, after an optional comment of up to 65,535 bytes.
        let earliest = max(bytes.count - 22 - 65_535, 0)
        guard bytes.count >= 22,
              let end = stride(from: bytes.count - 22, through: earliest, by: -1).first(where: { (try? number($0, 4)) == 0x0605_4b50 })
        else { throw Failure.damaged }
        var position = try number(end + 16, 4)
        for _ in 0..<(try number(end + 10, 2)) {
            guard try number(position, 4) == 0x0201_4b50 else { throw Failure.damaged }
            let nameLength = try number(position + 28, 2)
            let name = String(decoding: try slice(position + 46, nameLength), as: UTF8.self)
            entries[name] = Entry(
                method: try number(position + 10, 2), compressedSize: try number(position + 20, 4),
                size: try number(position + 24, 4), offset: try number(position + 42, 4)
            )
            position += 46 + nameLength + (try number(position + 30, 2)) + (try number(position + 32, 2))
        }
    }

    /// The content of a file in the archive, or `nil` if there is no such file.
    func data(_ name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        guard try number(entry.offset, 4) == 0x0403_4b50, entry.size <= Self.maximumEntrySize else { throw Failure.damaged }
        let start = entry.offset + 30 + (try number(entry.offset + 26, 2)) + (try number(entry.offset + 28, 2))
        let content = try slice(start, entry.compressedSize)
        switch entry.method {
        case 0: return Data(content)
        case 8:
            if entry.size == 0 { return Data() }
            var output = [UInt8](repeating: 0, count: entry.size)
            let written = content.withUnsafeBufferPointer { source in
                source.baseAddress.map {
                    compression_decode_buffer(&output, output.count, $0, source.count, nil, COMPRESSION_ZLIB)
                } ?? 0
            }
            guard written == entry.size else { throw Failure.damaged }
            return Data(output)
        default: throw Failure.damaged
        }
    }

    private func slice(_ start: Int, _ count: Int) throws -> ArraySlice<UInt8> {
        guard start >= 0, count >= 0, start <= bytes.count - count else { throw Failure.damaged }
        return bytes[start..<start + count]
    }

    private func number(_ start: Int, _ count: Int) throws -> Int {
        try slice(start, count).reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    // MARK: Writing

    static func data(for files: [(name: String, content: Data)]) throws -> Data {
        var output = Data(), directory = Data()
        func append(_ values: [(Int, Int)], to data: inout Data) {
            for (value, count) in values { for byte in 0..<count { data.append(UInt8(truncatingIfNeeded: value >> (8 * byte))) } }
        }
        for (name, content) in files {
            let compressed = content.isEmpty ? Data() : try (content as NSData).compressed(using: .zlib) as Data
            let offset = output.count
            // Version, flags (UTF-8 names), method, time, date (January 1, 1980), then sizes.
            let shared = [
                (20, 2), (0x0800, 2), (8, 2), (0, 2), (0x21, 2), (checksum(content), 4),
                (compressed.count, 4), (content.count, 4), (name.utf8.count, 2), (0, 2),
            ]
            append([(0x0403_4b50, 4)] + shared, to: &output)
            output.append(Data(name.utf8))
            output.append(compressed)
            append([(0x0201_4b50, 4), (20, 2)] + shared + [(0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)], to: &directory)
            directory.append(Data(name.utf8))
        }
        let start = output.count
        output.append(directory)
        append([(0x0605_4b50, 4), (0, 4), (files.count, 2), (files.count, 2), (directory.count, 4), (start, 4), (0, 2)], to: &output)
        return output
    }

    private static let checksumTable: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xedb8_8320 ^ (value >> 1) : value >> 1 }
    }

    private static func checksum(_ data: Data) -> Int {
        Int(~data.reduce(~UInt32(0)) { checksumTable[Int(($0 ^ UInt32($1)) & 0xff)] ^ ($0 >> 8) })
    }
}
