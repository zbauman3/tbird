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
        let paragraph = document.paragraph(at: position)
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
        let paragraph = document.paragraph(at: position)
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

    /// The units a choice stands for, seen from the current selection, or `nil` if there are none.
    /// If there are fewer than asked for, these are all there are.
    public func range(of unit: TextUnit, _ choice: UnitChoice, from selection: Range<Int>) -> Range<Int>? {
        let found: [Range<Int>]
        switch choice {
        case .current: return surrounding(unit, selection)
        case .previous(let count): found = complete(unit, .backward, from: selection.lowerBound, count: count)
        case .next(let count): found = complete(unit, .forward, from: selection.upperBound, count: count)
        case .first(let count, let container): found = Array(units(unit, in: surrounding(container, selection)).prefix(max(count, 0)))
        case .last(let count, let container): found = Array(units(unit, in: surrounding(container, selection)).suffix(max(count, 0)))
        }
        guard let first = found.first, let last = found.last else { return nil }
        return first.lowerBound..<last.upperBound
    }

    /// The unit around the cursor, or all units the selection touches.
    private func surrounding(_ unit: TextUnit, _ selection: Range<Int>) -> Range<Int> {
        let first = self.unit(unit, at: selection.lowerBound)
        let last = selection.isEmpty ? first : self.unit(unit, at: selection.upperBound)
        return first.lowerBound..<max(first.upperBound, last.upperBound)
    }

    /// Whole units on one side of a position, nearest paragraphs first, in document order.
    private func complete(_ unit: TextUnit, _ direction: Direction, from position: Int, count: Int) -> [Range<Int>] {
        guard unit != .document else { return [] }
        let paragraphs = document.paragraphs
        var result: [Range<Int>] = []
        switch direction {
        case .backward:
            for paragraph in paragraphs[..<paragraphs.firstIndex { $0.start >= position }].reversed() {
                if result.count >= count { break }
                let found = units(unit, in: paragraph).filter { $0.upperBound <= position }
                result = found.suffix(count - result.count) + result
            }
        case .forward:
            for paragraph in paragraphs[paragraphs.firstIndex { $0.end > position }...] {
                if result.count >= count { break }
                let found = units(unit, in: paragraph).filter { $0.lowerBound >= position }
                result += found.prefix(count - result.count)
            }
        }
        return result
    }

    private func units(_ unit: TextUnit, in range: Range<Int>) -> [Range<Int>] {
        if unit == .document { return range == 0..<document.length ? [range] : [] }
        return document.paragraphs(touching: range).flatMap { units(unit, in: $0) }
            .filter { range.lowerBound <= $0.lowerBound && $0.upperBound <= range.upperBound }
    }

    /// Empty paragraphs are only there for space, so they do not count.
    private func units(_ unit: TextUnit, in paragraph: LocatedParagraph) -> [Range<Int>] {
        if unit == .paragraph { return paragraph.range.isEmpty ? [] : [paragraph.range] }
        return ranges(of: unit, in: paragraph)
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
