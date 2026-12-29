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
        var paragraph = document.paragraph(at: position), start = position
        switch direction {
        case .backward:
            while start == paragraph.start {
                guard start > 0 else { return 0..<position }
                start -= 1
                if unit == .character { return start..<position }
                paragraph = document.paragraph(at: start)
            }
            if unit == .paragraph { return paragraph.start..<position }
            if unit == .character { return character(at: start - 1, in: paragraph).lowerBound..<position }
            let found = ranges(of: unit, in: paragraph).last { $0.lowerBound < start }
            return (found?.lowerBound ?? paragraph.start)..<position
        case .forward:
            while start == paragraph.end {
                guard start < end else { return position..<end }
                start += 1
                if unit == .character { return position..<start }
                paragraph = document.paragraph(at: start)
            }
            if unit == .paragraph { return position..<paragraph.end }
            if unit == .character { return position..<character(at: start, in: paragraph).upperBound }
            let found = ranges(of: unit, in: paragraph).first { $0.upperBound > start }
            return position..<(found?.upperBound ?? paragraph.end)
        }
    }

    /// The whole character that a position is in, without a look at the rest of the paragraph. Some take up several positions.
    private func character(at position: Int, in paragraph: LocatedParagraph) -> Range<Int> {
        let found = (paragraph.paragraph.text as NSString).rangeOfComposedCharacterSequence(at: position - paragraph.start)
        return paragraph.start + found.location..<paragraph.start + NSMaxRange(found)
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
        case .number(let number, let container, let isFromEnd):
            let all = units(unit, in: surrounding(container, selection))
            guard 1...max(all.count, 1) ~= number, !all.isEmpty else { return nil }
            found = [all[isFromEnd ? all.count - number : number - 1]]
        }
        guard let first = found.first, let last = found.last else { return nil }
        return first.lowerBound..<last.upperBound
    }

    /// The unit around the cursor, or all units the selection touches.
    private func surrounding(_ unit: TextUnit, _ selection: Range<Int>) -> Range<Int> {
        let last = self.unit(unit, at: selection.upperBound)
        guard !selection.isEmpty else { return last }
        // Where units touch, as the letters of a word do, the one before the selection does not count.
        let start = selection.lowerBound, first = units(unit, in: document.paragraph(at: start)).first { $0.contains(start) } ?? self.unit(unit, at: start)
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
