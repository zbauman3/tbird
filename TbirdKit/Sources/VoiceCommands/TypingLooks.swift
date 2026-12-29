import EditorCore
import Foundation
import SpeechInput

/// Some words, and when they were said, if that is known.
struct SaidWords {
    var text: String
    var starts: [WordStart] = []

    /// Where each word begins, and when it was said. Without times, it only finds what has spaces around it.
    fileprivate var words: [(position: Int, time: SuspendingClock.Instant?)] {
        if !starts.isEmpty { return starts.map { ($0.position, $0.time) } }
        var words: [(Int, SuspendingClock.Instant?)] = [], isInWord = false
        for (position, character) in text.enumerated() {
            if !character.isWhitespace, !isInWord { words.append((position, nil)) }
            isInWord = !character.isWhitespace
        }
        return words
    }

    var wordCount: Int { words.count }

    /// Only the end of the words. `text` has to be how they end.
    func ending(with text: String) -> SaidWords {
        let left = self.text.count - text.count
        return SaidWords(text: text, starts: starts.filter { $0.position >= left }.map { WordStart(position: $0.position - left, time: $0.time) })
    }

    var trimmed: SaidWords {
        var end = ending(with: String(text.drop { $0.isWhitespace && !$0.isNewline }))
        end.text = end.text.trimmingCharacters(in: .whitespaces)
        return end
    }
}

/// Remembers how text at the cursor was going to look before it changed. Words arrive some time after they were said,
/// and have to look as it was set when someone began to say them: bold only counts for the words after it.
struct TypingLooks {
    private struct Change {
        let time: SuspendingClock.Instant
        /// How many words were on screen, for sources that do not know when words were said.
        let wordsBefore: Int
        let before: TextFormat
    }

    private var changes: [Change] = []

    mutating func add(before: TextFormat, wordsBefore: Int, at time: SuspendingClock.Instant = .now) {
        changes.append(Change(time: time, wordsBefore: wordsBefore, before: before))
    }

    mutating func forget() { changes = [] }

    /// Forgets what cannot matter anymore, because later words were said after these.
    mutating func forget(through words: SaidWords) {
        if let last = words.starts.last { changes.removeAll { $0.time <= last.time } } else { changes = [] }
    }

    /// Where each look begins, in characters of the text. Empty if all of the words look as `now`.
    func looks(of words: SaidWords, now: TextFormat) -> [(position: Int, look: TextFormat)] {
        guard !changes.isEmpty else { return [] }
        var looks: [(position: Int, look: TextFormat)] = []
        for (index, word) in words.words.enumerated() {
            let change = changes.first { change in word.time.map { $0 < change.time } ?? (index < change.wordsBefore) }
            let look = change?.before ?? now
            if looks.last?.look != look { looks.append((looks.isEmpty ? 0 : word.position, look)) }
        }
        return looks.count == 1 && looks[0].look == now ? [] : looks
    }
}
