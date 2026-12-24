extension CommandTree {
    static let history = CommandNode.group("history", "History", "Take back a change, or bring it back", [
        .action("undo", "Undo", "Take back the last change", [
            "undo", "undo the last", "scratch that", "scratch it", "take that back", "take it back", "revert", "oops",
        ]) { [.run(.undo, times: $0.times)] },
        .action("redo", "Redo", "Bring back a change that was undone", [
            "redo", "put it back", "put that back", "bring it back", "bring that back",
        ]) { [.run(.redo, times: $0.times)] },
    ])
}
