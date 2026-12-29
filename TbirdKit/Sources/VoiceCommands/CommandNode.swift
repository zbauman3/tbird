import Decisions
import EditorCore
import SpokenText

/// One place in the command tree. Nodes with children ask a question, and the others do something.
///
/// The commands themselves are in the `Commands` folder. `agent-context/tuning-voice.md` explains
/// how to change them.
public struct CommandNode: Sendable {
    /// Unique among its siblings. Tests and training data use it, so avoid renaming.
    public let id: String
    /// Short name for feedback, such as "Bold".
    public let title: String
    /// What it means, for language models.
    public let meaning: String
    /// Typical wordings, for keyword matching. See `WordPattern`.
    public let phrases: [String]

    public private(set) var children: [CommandNode] = []
    /// The child to use when none of them fits.
    private(set) var otherwise: String?
    /// A phrase that starts with one of these words always means this node, so no model is asked. Only for words that
    /// cannot start anything else, because the words after them can be any text from the document.
    private(set) var firstWords: Set<String> = []
    /// Whether the children's phrases also lead to this node.
    private(set) var includesChildPhrases = true

    private(set) var build: (@Sendable (Details) -> [VoiceStep])?
    private(set) var usesTarget = false
    /// Whether the phrases themselves name the target, as "next word" does. Otherwise their words do
    /// not count: "letter spacing" is not about a letter.
    private(set) var phrasesNameTarget = false
    /// Takes free text, which comes after one of these wordings.
    private(set) var textAfter: [String] = []
    /// Takes two texts, with "with" between them.
    private(set) var hasReplacement = false
    /// A word at the end that belongs to the command, and not to the replacement: "replace A with B everywhere".
    private(set) var ending: String?
    /// The sibling that takes over when the phrase has words that nobody knows, as in "go to the word banana".
    private(set) var searchSibling: String?

    /// Whether "up" and "down" in the phrase matter. Plain code reads them.
    private(set) var readsUpOrDown = false
    /// Added after the current model was trained. Only the listed wordings lead here, and the model is not
    /// offered it: a choice it does not know makes it worse at the others. Remove this with a new model.
    private(set) var isUntrained = false

    /// A question with several answers.
    static func group(
        _ id: String, _ title: String, _ meaning: String, _ phrases: [String],
        includesChildPhrases: Bool = true, otherwise: String? = nil, firstWords: Set<String> = [], _ children: [CommandNode]
    ) -> CommandNode {
        var node = CommandNode(id: id, title: title, meaning: meaning, phrases: phrases)
        node.children = children
        node.otherwise = otherwise
        node.firstWords = firstWords
        node.includesChildPhrases = includesChildPhrases
        return node
    }

    /// A question whose answers' phrases are all that leads to it.
    static func group(_ id: String, _ title: String, _ meaning: String, _ children: [CommandNode]) -> CommandNode {
        group(id, title, meaning, [], children)
    }

    /// Something to do. The closure turns what else the phrase says into steps.
    static func action(
        _ id: String, _ title: String, _ meaning: String, _ phrases: [String],
        usesTarget: Bool = false, phrasesNameTarget: Bool = false, textAfter: [String] = [], ending: String? = nil, hasReplacement: Bool = false, searchSibling: String? = nil, readsUpOrDown: Bool = false, isUntrained: Bool = false,
        _ build: @escaping @Sendable (Details) -> [VoiceStep]
    ) -> CommandNode {
        var node = CommandNode(id: id, title: title, meaning: meaning, phrases: phrases)
        node.build = build
        node.usesTarget = usesTarget
        node.phrasesNameTarget = phrasesNameTarget
        node.textAfter = textAfter
        node.ending = ending
        node.hasReplacement = hasReplacement
        node.searchSibling = searchSibling
        node.readsUpOrDown = readsUpOrDown
        node.isUntrained = isUntrained
        return node
    }

    /// A change to the text the phrase names, or to the selection if it names none.
    static func change(_ id: String, _ title: String, _ meaning: String, _ phrases: [String], _ command: EditorCommand) -> CommandNode {
        action(id, title, meaning, phrases, usesTarget: true) { $0.selectingTarget + [.run(command)] }
    }

    private init(id: String, title: String, meaning: String, phrases: [String]) {
        self.id = id
        self.title = title
        self.meaning = meaning
        self.phrases = phrases
    }

    /// Every wording that leads here.
    public var allPhrases: [String] {
        phrases + (includesChildPhrases ? children.flatMap(\.allPhrases) : [])
    }

    /// The words of this node itself.
    var vocabulary: Set<String> { Set((phrases + textAfter).flatMap { WordPattern.prepared($0).words }) }

    func child(_ id: String?) -> CommandNode? { children.first { $0.id == id } }

    /// What to ask the model to choose between the children.
    public func question(path: [String], includingUntrained: Bool = true) -> Question {
        Question(
            id: (["command"] + path).joined(separator: "."),
            prompt: path.isEmpty ? "What does the user want the text editor to do?" : "\(meaning). Which one does the user want?",
            choices: children.filter { includingUntrained || !$0.isUntrained }.map { Choice(id: $0.id, meaning: $0.meaning, phrases: $0.allPhrases) }
        )
    }
}

/// What a phrase says besides the action.
public struct Details: Hashable, Sendable {
    public internal(set) var target: Target?
    /// A number that does not count the target, such as a font size.
    public internal(set) var number: Double?
    public internal(set) var text: String?
    public internal(set) var replacement: String?
    /// Backward is up.
    public internal(set) var upOrDown: Direction?

    /// How often to repeat something: "undo 3 times".
    var times: Int { number.map { Int(min(max($0, 1), 100)) } ?? 1 }

    /// The step that selects the target, if the phrase names one.
    var selectingTarget: [VoiceStep] { target.map { $0.steps(countingFrom: .next) } ?? [] }
}

/// One thing to do. A phrase can take several.
public enum VoiceStep: Hashable, Sendable {
    /// Runs an editor command. If it applies fewer times than asked, that is fine, but not zero times.
    case run(EditorCommand, times: Int = 1)
    /// Moves the cursor up or down on the screen. Only the view knows where lines end.
    case moveLine(Direction, times: Int = 1)
    /// Goes on only if some text is selected.
    case requireSelection
    case clipboard(ClipboardAction)
    /// Writes marks at the cursor, such as a comma or a new line.
    case write(SpokenText)
    /// Does nothing, and tells the user why.
    case refuse(String)
}

public enum ClipboardAction: String, Hashable, Sendable {
    case cut, copy, copyPlain, paste, pastePlain
}
