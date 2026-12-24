import EditorCore
import Foundation

/// Word (.docx) import and export. Nothing outside this module knows about Word.
public enum WordFile {
    public static let converter = DocumentConverter(
        title: "Word",
        typeIdentifier: "org.openxmlformats.wordprocessingml.document",
        fileExtension: "docx",
        read: { try document(from: $0) },
        write: { try data(for: $0) }
    )

    public enum ReadError: LocalizedError, Equatable {
        case damaged
        case protectedOrOld

        public var errorDescription: String? {
            switch self {
            case .damaged: "This file is damaged or is not a Word document."
            case .protectedOrOld: "This Word document has a password or uses the older .doc format."
            }
        }

        public var recoverySuggestion: String? {
            switch self {
            case .damaged: "Ask for another copy of the file, or try opening it in Word."
            case .protectedOrOld: "In Word, remove the password or save a copy as .docx, then open that copy."
            }
        }
    }

    public static func document(from data: Data) throws -> ImportedDocument {
        // Older and encrypted files share a container format that starts this way.
        if data.starts(with: [0xd0, 0xcf, 0x11, 0xe0]) { throw ReadError.protectedOrOld }
        do {
            var reader = try WordReader(ZipArchive(data))
            return try reader.read()
        } catch is ZipArchive.Failure {
            throw ReadError.damaged
        }
    }

    public static func data(for document: RichDocument) throws -> Data {
        var writer = WordWriter()
        return try ZipArchive.data(for: writer.files(for: document))
    }
}

/// Word measures most things in twentieths of a point.
let twipsPerPoint = 20.0
/// Word's usual indent of half an inch, in twentieths of a point.
let indentTwips = 720.0

extension DocumentColor {
    /// Reads "RRGGBB". Returns `nil` for "auto" and anything else.
    init?(hex: String?) {
        guard let hex, hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    var hex: String {
        [red, green, blue].map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}
