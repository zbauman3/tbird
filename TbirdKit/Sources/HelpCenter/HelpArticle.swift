import EditorCore
import Foundation
import MarkdownFormat

/// One text in the Help window.
///
/// To add one, write a Markdown file in `Articles`, give it a name here, and list it in `all`. Its first line is the title, such as
/// "# Voice Commands".
public struct HelpArticle: Identifiable, Sendable {
    /// The name of the file, without its ending.
    public let id: String
    public let title: String
    public let document: RichDocument
    /// The file as it was written.
    let markdown: String

    /// The first paragraph below the title, which says what the article is about.
    var opening: String {
        for case .paragraph(let paragraph) in document.blocks.dropFirst() where !paragraph.text.isEmpty { return paragraph.text }
        return ""
    }

    // What to do, what to say, and what else to know.
    public static let voiceCommands = HelpArticle("voice-commands", columnWidths: [0.2, 0.36, 0.44])
    // The key, its action, and what that does.
    public static let shortcutMode = HelpArticle("shortcut-mode", columnWidths: [0.1, 0.43, 0.47])

    /// In the order of the list in the window.
    public static let all = [voiceCommands, shortcutMode]

    /// `columnWidths` is the share that each column takes, for the tables with as many columns. Markdown cannot say that.
    private init(_ id: String, columnWidths: [Double] = []) {
        guard let file = Bundle.module.url(forResource: id, withExtension: "md", subdirectory: "Articles"),
              let markdown = try? String(contentsOf: file, encoding: .utf8) else { preconditionFailure("There is no article called \(id).") }
        self.init(id: id, markdown: markdown, columnWidths: columnWidths)
    }

    init(id: String, markdown: String, columnWidths: [Double] = []) {
        var blocks = MarkdownFile.document(from: markdown).document.blocks
        if case .paragraph(var title) = blocks.first, title.format.style == .heading1 {
            title.format.style = .title
            blocks[0] = .paragraph(title)
        }
        self.id = id
        self.markdown = markdown
        title = if case .paragraph(let first) = blocks.first { first.text } else { id }
        document = RichDocument(blocks.map { block in
            guard case .table(let table) = block, table.columnCount == columnWidths.count else { return block }
            return .table(Table(cells: table.rows, columnWidths: columnWidths))
        })
    }
}
