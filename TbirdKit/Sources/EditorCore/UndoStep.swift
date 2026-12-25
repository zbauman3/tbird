/// The document that an undo step goes back to.
///
/// The latest step keeps the whole document, because more typing can join it. When the next step
/// starts, only the blocks that differ stay, so that a long history takes little memory.
@MainActor
final class UndoStep {
    private enum Content {
        case all(RichDocument)
        /// What to replace in the document that came after it.
        case difference(BlockReplacement)
    }

    private var content: Content

    init(_ document: RichDocument) { content = .all(document) }

    func shorten(followedBy next: RichDocument) {
        if case .all(let document) = content { content = .difference(next.difference(to: document)) }
    }

    /// Steps are undone in order, so the current document is always the one that came after this.
    func document(before current: RichDocument) -> RichDocument {
        switch content {
        case .all(let document): return document
        case .difference(let difference):
            var document = current
            document.apply(difference)
            return document
        }
    }
}
