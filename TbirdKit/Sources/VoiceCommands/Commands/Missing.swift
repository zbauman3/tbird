import Decisions

/// Something people may ask for that tbird does not have, in the window or by voice (ADR-0037).
///
/// A language model only picks from what exists, so it can take such a request for the closest command:
/// "3 points bigger" became size 3. Plain code catches that, and works with every model.
struct MissingCommand: Sendable {
    let id: String
    /// How people ask for it. See `WordPattern`. Leave out wordings that can also mean something else.
    let phrases: [String]
    /// The branches of the tree that such a request is mistaken for, such as "change.size". Readings from
    /// other branches count: "make the space between the lines bigger" is not about the size of text.
    let mistakenFor: [String]
    /// What to tell the user, with something to say instead.
    let message: String
    /// Whether it also counts for wordings that are listed for another command. "Move … up" is listed for the cursor.
    var includesListed = false

    /// Whether the phrase of this reading asks for what is missing.
    func explains(_ reading: Reading) -> Bool {
        // Only listed wordings: there was nothing to guess. Words to look for or to write can be anything.
        guard includesListed || !reading.isListed, reading.details.text == nil, reading.details.replacement == nil else { return false }
        let path = reading.path.joined(separator: ".") + "."
        guard !reading.isUnderstood || mistakenFor.contains(where: { path.hasPrefix($0 + ".") }) else { return false }
        let words = Words(reading.phrase).texts
        return phrases.contains { WordPattern.prepared($0).firstMatch(in: words) != nil }
    }
}

extension MissingCommand {
    static let standard = [
        MissingCommand(
            id: "size-step",
            phrases: ["bigger", "larger", "smaller", "enlarge", "shrink", "increase … size", "decrease … size", "reduce … size"],
            mistakenFor: ["change.size"],
            message: "Say an exact size instead, such as “size 18”."
        ),
        MissingCommand(
            id: "weight",
            phrases: ["lighter", "heavier", "thinner", "thicker", "semibold", "semi bold", "font weight", "medium weight"],
            mistakenFor: ["change.size"],
            message: "tbird only has normal and bold text. Try “bold”."
        ),
        MissingCommand(
            id: "letter-spacing",
            phrases: ["letter spacing", "kerning", "space between … letters", "spread … letters", "letters closer", "letters further apart", "letters farther apart"],
            mistakenFor: ["change"],
            message: "tbird cannot change the space between letters."
        ),
        MissingCommand(
            id: "small-caps",
            phrases: ["small caps", "small capitals"],
            mistakenFor: ["change"],
            message: "tbird has no small caps. Try “uppercase”."
        ),
        MissingCommand(
            id: "except",
            phrases: ["except", "everything but", "all but", "apart from", "besides"],
            mistakenFor: ["change", "select", "navigate"],
            message: "I can only do that in one place at a time. Select the text first."
        ),
        MissingCommand(
            id: "move-text",
            phrases: ["move this", "move that", "move it"] + ["", "last ", "first ", "next ", "previous "].flatMap { place in
                ["word", "sentence", "paragraph"].map { "move the \(place)\($0)" }
            },
            // "Move this to the right" is about the paragraph.
            mistakenFor: ["navigate"],
            message: "I can’t move text. Say “cut”, go to the new place, and say “paste”.",
            includesListed: true
        ),
        MissingCommand(
            id: "paste-elsewhere",
            phrases: ["at the end", "at the start", "at the beginning", "at the top", "at the bottom", "after the", "before the", "above the", "below the"].map {
                "paste … \($0)"
            },
            mistakenFor: ["change.clipboard"],
            message: "I can only paste at the cursor. Go to the new place first, and then say “paste”.",
            includesListed: true
        ),
        // Not commands, but models hear one in them.
        MissingCommand(
            id: "not",
            phrases: ["dont", "do not", "never", "didnt", "did not"].flatMap { no in
                ["delete", "remove", "erase", "undo", "redo", "replace", "cut", "copy", "paste", "select", "go", "say", "add", "insert", "make", "change"].map { "\(no) \($0)" }
            },
            // "Don’t make this bold" turns it off.
            mistakenFor: ["change.delete", "change.clipboard", "change.replace", "change.table", "change.copy-style", "history", "select", "navigate"],
            message: "Nothing changed, because you said “don’t”."
        ),
        MissingCommand(
            id: "question",
            phrases: ["how do i", "how do you", "how can i", "how to", "what happens", "what does", "why did", "why does", "why is", "why was"],
            mistakenFor: ["change", "select", "navigate", "history"],
            message: "I can only take commands. All of them are in Help > tbird Help."
        ),
    ]
}
