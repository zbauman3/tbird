import Foundation

/// Counts for a document or a selection.
public struct TextStatistics: Hashable, Sendable {
    public let words: Int
    public let characters: Int
    public let charactersWithoutSpaces: Int
    /// Paragraphs that contain something other than spaces.
    public let paragraphs: Int

    public init(_ text: String) {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        self.words = words
        characters = text.count { !$0.isNewline }
        charactersWithoutSpaces = text.count { !$0.isWhitespace }
        paragraphs = text.split(separator: "\n").count { $0.contains { !$0.isWhitespace } }
    }
}
