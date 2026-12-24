import Foundation

/// Converts documents to and from another file format.
///
/// Each outside format lives in its own module and offers one of these. The rest of the app only
/// sees `RichDocument`, so formats can be added or replaced without touching the editor.
public struct DocumentConverter: Sendable {
    /// The format's name, as shown in menus.
    public let title: String
    /// The uniform type identifier.
    public let typeIdentifier: String
    public let fileExtension: String
    public let read: (@Sendable (Data) throws -> ImportedDocument)?
    public let write: (@Sendable (RichDocument) throws -> Data)?

    public init(
        title: String, typeIdentifier: String, fileExtension: String,
        read: (@Sendable (Data) throws -> ImportedDocument)? = nil,
        write: (@Sendable (RichDocument) throws -> Data)? = nil
    ) {
        self.title = title
        self.typeIdentifier = typeIdentifier
        self.fileExtension = fileExtension
        self.read = read
        self.write = write
    }
}

public struct ImportedDocument: Sendable {
    public var document: RichDocument
    /// What the file had that tbird does not support, in the order it was found.
    public var leftOut: [LeftOutItem]

    public init(_ document: RichDocument, leftOut: [LeftOutItem] = []) {
        self.document = document
        self.leftOut = leftOut
    }
}

/// Something an import could not keep.
public struct LeftOutItem: Hashable, Sendable {
    /// Such as "Images".
    public let name: String
    public var count: Int
    /// What happened to it, when it was not simply dropped.
    public let note: String?

    public init(_ name: String, count: Int = 1, note: String? = nil) {
        self.name = name
        self.count = count
        self.note = note
    }
}

extension [LeftOutItem] {
    /// Counts one more of something.
    public mutating func add(_ name: String, note: String? = nil) {
        if let index = firstIndex(where: { $0.name == name }) {
            self[index].count += 1
        } else {
            append(LeftOutItem(name, note: note))
        }
    }
}
