import EditorCore
import Foundation

/// Web pages, and what browsers and many other apps put on the clipboard. Nothing outside this
/// module knows about HTML.
public enum HTMLFile {
    public static let converter = DocumentConverter(
        title: "Web Page",
        typeIdentifier: "public.html",
        fileExtension: "html",
        read: { document(from: $0) },
        write: { Data(HTMLWriter.page(for: $0).utf8) }
    )

    public static func document(from html: Data) -> ImportedDocument {
        guard let root = Node.parse(html) else { return ImportedDocument(RichDocument()) }
        var reader = HTMLReader(root)
        return reader.read()
    }
}

/// One indent level in points, the same as in Word and Google Docs.
let indentPoints = 36.0
/// CSS counts line height from the font size. tbird counts it from a normal line, which is taller.
let normalLineHeight = 1.2

extension DocumentColor {
    var hex: String {
        "#" + [red, green, blue].map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }

    var isNeutral: Bool { max(red, green, blue) - min(red, green, blue) <= 0.12 }
    /// Black, or a dark gray that a website uses as its ordinary text color.
    var isNearBlack: Bool { isNeutral && max(red, green, blue) <= 0.3 }
    var isLightGray: Bool { isNeutral && min(red, green, blue) >= 0.75 }
    var isNearWhite: Bool { isNeutral && min(red, green, blue) >= 0.93 }

    func isClose(to other: DocumentColor?) -> Bool {
        guard let other else { return false }
        return abs(red - other.red) < 0.005 && abs(green - other.green) < 0.005 && abs(blue - other.blue) < 0.005
    }
}
