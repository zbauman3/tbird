import Foundation

public enum TextUnit: String, Hashable, Sendable, CaseIterable {
    case character, word, sentence, paragraph, document
}

public enum Direction: String, Hashable, Sendable, CaseIterable {
    case backward, forward
}

/// Finds words, sentences, and other units in a document.
public struct TextNavigator {
    private let document: RichDocument

    public init(_ document: RichDocument) {
        self.document = document
    }

    /// The unit around a position. Between two units, the one before the position is used.
    public func unit(_ unit: TextUnit, at position: Int) -> Range<Int> {
        let paragraph = document.paragraphs(touching: position..<position)[0]
        switch unit {
        case .document: return 0..<document.length
        case .paragraph: return paragraph.range
        case .character, .word, .sentence:
            let units = ranges(of: unit, in: paragraph)
            return units.last { $0.lowerBound < position && position <= $0.upperBound }
                ?? units.first { $0.contains(position) }
                ?? position..<position
        }
    }

    /// The nearest whole or partial unit on one side of a position, for deleting and moving.
    ///
    /// Going backward from the middle of a word, this is the start of the word up to the position.
    public func neighbor(_ unit: TextUnit, _ direction: Direction, from position: Int) -> Range<Int> {
        let end = document.length
        if unit == .document { return direction == .backward ? 0..<position : position..<end }
        let paragraph = document.paragraphs(touching: position..<position)[0]
        switch direction {
        case .backward:
            if position == paragraph.start {
                guard position > 0 else { return 0..<0 }
                if unit == .character { return (position - 1)..<position }
                let earlier = neighbor(unit, .backward, from: position - 1)
                return earlier.lowerBound..<position
            }
            if unit == .paragraph { return paragraph.start..<position }
            let found = ranges(of: unit, in: paragraph).last { $0.lowerBound < position }
            return (found?.lowerBound ?? paragraph.start)..<position
        case .forward:
            if position == paragraph.end {
                guard position < end else { return end..<end }
                if unit == .character { return position..<(position + 1) }
                let later = neighbor(unit, .forward, from: position + 1)
                return position..<later.upperBound
            }
            if unit == .paragraph { return position..<paragraph.end }
            let found = ranges(of: unit, in: paragraph).first { $0.upperBound > position }
            return position..<(found?.upperBound ?? paragraph.end)
        }
    }

    /// The complete unit before or after a position, for selecting.
    public func adjacent(_ unit: TextUnit, _ direction: Direction, from position: Int) -> Range<Int> {
        let near = neighbor(unit, direction, from: position)
        switch direction {
        case .backward: return self.unit(unit, at: min(near.lowerBound + 1, document.length))
        case .forward: return self.unit(unit, at: near.upperBound)
        }
    }

    /// The units in a paragraph. Sentences do not include the space after them.
    private func ranges(of unit: TextUnit, in paragraph: LocatedParagraph) -> [Range<Int>] {
        let text = paragraph.paragraph.text as NSString
        let options: NSString.EnumerationOptions = switch unit {
        case .character: .byComposedCharacterSequences
        case .word: .byWords
        default: .bySentences
        }
        var result: [Range<Int>] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: options) { found, range, _, _ in
            var length = range.length
            if unit == .sentence, let found {
                length = (found as NSString).length
                while length > 0, let scalar = Unicode.Scalar((found as NSString).character(at: length - 1)),
                      CharacterSet.whitespaces.contains(scalar) { length -= 1 }
            }
            if length > 0 {
                let start = paragraph.start + range.location
                result.append(start..<(start + length))
            }
        }
        return result
    }
}
