import Foundation

extension Range where Bound == Int {
    /// An empty range: a cursor.
    init(at position: Int) {
        self = position..<position
    }

    /// The same place after one part of a text changed. Inside that part, it stays as close as it can.
    func moved(from old: String, to new: String) -> Range<Int> {
        let old = Array(old.utf16), text = new as NSString, new = Array(new.utf16)
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let suffix = Swift.min(zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count, Swift.min(old.count, new.count) - prefix)
        func move(_ position: Int) -> Int {
            if position <= prefix { return position }
            if position >= old.count - suffix { return position + new.count - old.count }
            let position = Swift.min(position, new.count - suffix)
            // Never inside a character, such as an emoji.
            return position < new.count ? text.rangeOfComposedCharacterSequence(at: position).location : position
        }
        let start = move(lowerBound)
        return start..<Swift.max(move(upperBound), start)
    }
}
