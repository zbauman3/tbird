import Foundation

/// Counts for a document or a selection.
public struct TextStatistics: Hashable, Sendable {
    public let words: Int
    public let characters: Int
    public let charactersWithoutSpaces: Int
    /// Paragraphs that contain something other than spaces.
    public let paragraphs: Int

    public init(_ text: String) {
        words = Self.words(in: text)
        var characters = 0, withoutSpaces = 0, paragraphs = 0, isInParagraph = false
        for character in text {
            if character.isNewline {
                isInParagraph = false
                continue
            }
            characters += 1
            if character.isWhitespace { continue }
            withoutSpaces += 1
            if !isInParagraph { paragraphs += 1 }
            isInParagraph = true
        }
        (self.characters, charactersWithoutSpaces, self.paragraphs) = (characters, withoutSpaces, paragraphs)
    }

    /// Only the words, which is faster than everything.
    public static func words(in text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in count += 1 }
        return count
    }
}
