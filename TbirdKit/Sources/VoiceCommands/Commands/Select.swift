import EditorCore

private let verbs = ["select", "grab", "pick", "choose"]

extension CommandTree {
    static let select = CommandNode.group("select", "Select", "Select text, so that something can be done with it", verbs, otherwise: "search", firstWords: ["select"], [
        .action(
            "unit", "Select", "Select words, sentences, paragraphs, or everything",
            verbs.flatMap { verb in TargetQuestions.unit.choices.flatMap(\.phrases).map { "\(verb) … \($0)" } } + ["select all"], usesTarget: true, phrasesNameTarget: true, searchSibling: "search"
        ) { $0.selectingTarget },
        .group("extend", "Extend the selection", "Make the selection larger, keeping what is already selected", [
            .action(
                "end", "Select to the end of", "Up to the end of something",
                ["select to … end", "select … to the end", "select up to … end", "extend … end", "select to … bottom"], usesTarget: true
            ) { $0.movingToEdge(.forward, extending: true) },
            .action(
                "start", "Select to the start of", "Back to the start of something",
                ["start", "beginning", "top"].flatMap { ["select to … \($0)", "select back to … \($0)", "select … to the \($0)", "extend … \($0)"] }, usesTarget: true
            ) { $0.movingToEdge(.backward, extending: true) },
            .action(
                "unit", "Extend the selection by", "By some words, sentences, or paragraphs",
                ["word", "words", "sentence", "sentences", "paragraph", "paragraphs", "character", "characters", "letter", "letters"]
                    .flatMap { ["add … \($0)", "also select … \($0)", "extend … \($0)", "include … \($0)", "select … more \($0)"] }, usesTarget: true, phrasesNameTarget: true
            ) { details in
                guard let target = details.target else { return [.refuse("Extend it by what? Try “add the next word”.")] }
                guard let unit = target.textUnit else { return [target.refusal] }
                return [.run(.move(target.position == .previous ? .backward : .forward, unit, extending: true), times: target.count ?? 1)]
            },
        ]),
        .action("none", "Deselect", "Select nothing", ["deselect", "unselect", "select nothing", "select none", "clear … selection", "drop … selection"]) { _ in
            [.requireSelection, .run(.collapseSelection(.forward))]
        },
        .action("search", "Select", "Select words the user names", ["find", "search for", "look for"], textAfter: verbs + ["find", "search for", "look for"]) { details in
            guard let text = details.text else { return [.refuse("Select what? Try “select last word”.")] }
            return [.run(.find(FindQuery(text), .forward))]
        },
    ])
}
