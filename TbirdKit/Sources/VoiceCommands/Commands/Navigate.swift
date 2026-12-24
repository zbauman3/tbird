import EditorCore

private let unitWords = ["character", "letter", "word", "words", "sentence", "sentences", "paragraph", "paragraphs", "line", "lines"]
private let jumps = ["go to", "move to", "jump to", "skip to", "take me to", "put the cursor", "move the cursor"]

extension CommandTree {
    static let navigate = CommandNode.group(
        "navigate", "Go", "Move the cursor to another place without selecting text",
        ["go", "move", "jump", "skip", "take me", "put the cursor", "move the cursor", "place the cursor", "scroll"], otherwise: "search",
        [
            .group("step", "Move", "Move the cursor back or forward by some amount", [
                step("back", "Move back", .backward, ["back", "backward", "backwards", "go left", "move left", "back up"]),
                step("forward", "Move forward", .forward, ["forward", "forwards", "ahead", "go right", "move right"]),
            ]),
            .action(
                "unit", "Go to", "Move the cursor to a nearby or numbered word, sentence, or paragraph",
                ["next", "previous", "first", "last", "following"].flatMap { place in unitWords.map { "\(place) \($0)" } + unitWords.map { "\(place) … \($0)" } }
                    + unitWords.flatMap { ["go to … \($0)", "move to … \($0)", "jump to … \($0)", "skip … \($0)"] },
                usesTarget: true, phrasesNameTarget: true, searchSibling: "search"
            ) { details in
                guard var target = details.target else { return [] }
                // "Skip 3 words" means past them, and "the next 3 words" cannot be a place.
                if let count = target.count, count > 1, let unit = target.textUnit {
                    return [.run(.move(target.position == .previous ? .backward : .forward, unit, extending: false), times: count)]
                }
                target.count = nil
                return target.steps(countingFrom: .next) + [.run(.collapseSelection(.backward))]
            },
            .group("edge", "Go to", "Move the cursor to the start or end of something", [
                edge("start", "start", .backward, ["start", "beginning", "top"]),
                edge("end", "end", .forward, ["end", "bottom"]),
            ]),
            .group("heading", "Go to", "Move the cursor to another heading or section", [
                .action("next", "Next heading", "The heading after the cursor", headings(["next", "following"])) { [.run(.moveToHeading(.forward), times: $0.times)] },
                .action("previous", "Previous heading", "The heading before the cursor", headings(["previous", "last", "back a", "back one"])) {
                    [.run(.moveToHeading(.backward), times: $0.times)]
                },
            ]),
            .group("cell", "Go to", "Move the cursor to another table cell", [
                .action("next", "Next cell", "The next table cell", ["next cell", "go … next cell", "move … next cell"]) { [.run(.moveToCell(.forward), times: $0.times)] },
                .action("previous", "Previous cell", "The previous table cell", ["previous cell", "go … previous cell", "move … previous cell", "back a cell"]) {
                    [.run(.moveToCell(.backward), times: $0.times)]
                },
            ]),
            .action("line", "Move", "Move the cursor up or down by lines", ["go up", "go down", "move up", "move down", "up", "down"]) { _ in
                [Target.linesRefusal]
            },
            .action("search", "Go to", "Move the cursor to words the user names", ["go to", "jump to", "skip to", "take me to"], textAfter: jumps) { details in
                guard let text = details.text else { return [.refuse("Go where? Try “go to the end”.")] }
                return [.run(.find(FindQuery(text), .forward)), .run(.collapseSelection(.backward))]
            },
        ]
    )

    private static func step(_ id: String, _ title: String, _ direction: Direction, _ phrases: [String]) -> CommandNode {
        .action(id, title, "\(title) by some amount", phrases, usesTarget: true) { details in
            guard let target = details.target else { return [.run(.move(direction, .character, extending: false), times: details.times)] }
            guard let unit = target.textUnit else { return [Target.linesRefusal] }
            return [.run(.move(direction, unit, extending: false), times: target.count ?? 1)]
        }
    }

    private static func headings(_ places: [String]) -> [String] {
        ["heading", "header", "section"].flatMap { name in places.flatMap { ["\($0) \(name)", "go … \($0) \(name)", "move … \($0) \(name)", "jump … \($0) \(name)"] } }
    }

    private static func edge(_ id: String, _ name: String, _ direction: Direction, _ words: [String]) -> CommandNode {
        .action(
            id, "Go to the \(name) of", "The \(name) of something, or of the whole document",
            words.flatMap { word in
                [word, "\(word) of"] + ["go", "move", "jump", "skip", "go to", "move to", "jump to", "skip to", "put the cursor"].flatMap { ["\($0) … \(word)", "\($0) … \(word) of"] }
            }, usesTarget: true
        ) { $0.movingToEdge(direction, extending: false) }
    }
}

extension Details {
    /// Goes to the start or end of the target. With nothing named, that is the whole document.
    func movingToEdge(_ direction: Direction, extending: Bool) -> [VoiceStep] {
        guard let target else { return [.run(.moveToEdge(direction, .document, extending: extending))] }
        guard let unit = target.textUnit else { return [Target.linesRefusal] }
        if !extending, let position = target.position, position != .current {
            return target.steps(countingFrom: .next) + [.run(.collapseSelection(direction))]
        }
        return [.run(.moveToEdge(direction, unit, extending: extending))]
    }
}
