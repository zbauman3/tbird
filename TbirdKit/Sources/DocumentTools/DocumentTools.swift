import EditorCore
import Foundation
import MCPServer

/// A document that AI apps can use.
@MainActor
public struct OpenDocument {
    /// Stays the same while the document is open.
    public let id: String
    public let name: String
    public let session: EditorSession

    public init(id: String, name: String, session: EditorSession) {
        self.id = id
        self.name = name
        self.session = session
    }
}

/// Where the tools find documents. The app decides which ones they may use.
@MainActor
public protocol DocumentLibrary: AnyObject {
    /// The one in front comes first.
    var documents: [OpenDocument] { get }
    /// Opens a new document. Returns `nil` if that is not possible.
    func create(named name: String, _ content: RichDocument) -> OpenDocument?
    /// The exact name of a font family that is installed, or `nil`.
    func fontFamily(named name: String) -> String?
    /// Called after each change, so that the app can tell the user. `range` is the first paragraph that is different now.
    func didChange(_ document: OpenDocument, at range: Range<Int>)
}

/// Lets AI apps read and change open documents as text in an outside format, such as Markdown.
///
/// Changes go through `EditorSession`, like all others. Each call is one step to undo. What the format
/// cannot hold, such as fonts and colors, stays wherever the text stays (see `FormatMerge`).
///
/// Converting a long document takes a while, so this happens in the background, and people can go on writing.
@MainActor
public final class DocumentTools {
    weak var library: (any DocumentLibrary)?
    private let format: TextFormatConverter

    /// `format` has to be a text format that can be read and written.
    public init(library: any DocumentLibrary, format: DocumentConverter) {
        guard let read = format.read, let write = format.write else { preconditionFailure("\(format.title) cannot be read and written") }
        self.library = library
        self.format = TextFormatConverter(read: read, write: write)
    }

    public func call(_ call: ToolCall) async -> ToolResult {
        do {
            switch call.name {
            case "list_documents": return await list()
            case "read_document": return try await read(call.arguments)
            case "read_selection": return try await readSelection(call.arguments)
            case "edit_document": return try await edit(call.arguments)
            case "rewrite_document": return try await rewrite(call.arguments)
            case "read_formatting": return try readFormatting(call.arguments)
            case "format_document": return try format(call.arguments)
            case "create_document": return try await create(call.arguments)
            default: return .error("tbird has no tool named \(call.name).")
            }
        } catch let problem as Problem {
            return .error(problem.message)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    struct Problem: Error { let message: String }

    // MARK: Reading

    private func list() async -> ToolResult {
        let documents = library?.documents ?? []
        if documents.isEmpty { return ToolResult("No documents are open.") }
        let words = await Self.words(in: documents.map(\.session.document))
        return ToolResult(zip(documents, words).enumerated().map { index, item in
            "\(item.0.id): \(item.0.name) (\(item.1) words\(index == 0 ? ", in front" : ""))"
        }.joined(separator: "\n"))
    }

    @concurrent private static func words(in documents: [RichDocument]) async -> [Int] {
        documents.map { TextStatistics.words(in: $0.text) }
    }

    private func read(_ arguments: [String: JSON]) async throws -> ToolResult {
        let document = try document(arguments, isRequired: false)
        let lines = try await format.text(document.session.document).split(separator: "\n", omittingEmptySubsequences: false)
        let first = max(arguments["first_line"]?.int ?? 1, 1), count = max(arguments["line_count"]?.int ?? lines.count, 1)
        guard lines.contains(where: { !$0.isEmpty }) else { return ToolResult("\(Self.label(document)) is empty.") }
        guard first <= lines.count else { throw Problem(message: "The document only has \(lines.count) lines.") }
        let part = lines[(first - 1)...].prefix(count)
        let range = part.count < lines.count ? " Lines \(first) to \(first + part.count - 1) of \(lines.count):" : ""
        return ToolResult("\(Self.label(document)).\(range)", part.joined(separator: "\n"))
    }

    private func readSelection(_ arguments: [String: JSON]) async throws -> ToolResult {
        let document = try document(arguments, isRequired: false), session = document.session
        guard session.selection.isEmpty else {
            return ToolResult("Selected in \(Self.label(document)):", try await format.text(session.document.content(in: session.selection)))
        }
        let paragraph = session.document.content(in: session.firstParagraph.range)
        return ToolResult("Nothing is selected in \(Self.label(document)). The cursor is in this paragraph:", try await format.text(paragraph))
    }

    // MARK: Changing

    private func edit(_ arguments: [String: JSON]) async throws -> ToolResult {
        let document = try document(arguments, isRequired: true)
        let old = try string("old_text", arguments), new = try string("new_text", arguments), replacesAll = arguments["replace_all"]?.bool == true
        guard !old.isEmpty else { throw Problem(message: "old_text is empty. To fill an empty document, use rewrite_document.") }
        return try await change(document) { before in
            let count = before.ranges(of: old).count
            guard count > 0 else {
                throw Problem(message: "old_text is not in the document. The user may have changed it. Read the document again, and copy the text exactly, with its marks.")
            }
            guard count == 1 || replacesAll else {
                throw Problem(message: "old_text is in the document \(count) times. Add text around it so that it fits one place, or set replace_all.")
            }
            return before.replacing(old, with: new)
        }
    }

    private func rewrite(_ arguments: [String: JSON]) async throws -> ToolResult {
        let document = try document(arguments, isRequired: true), text = try string("text", arguments)
        return try await change(document) { _ in text }
    }

    /// Works a change out in the background. If the user writes something meanwhile, that starts again
    /// with the new content, so nothing gets lost.
    private func change(_ document: OpenDocument, _ edit: @escaping @Sendable (String) throws -> String) async throws -> ToolResult {
        let session = document.session
        var change: TextFormatConverter.Change, tries = 0
        repeat {
            session.finishTyping()
            let content = session.document
            tries += 1
            // Someone who never stops would keep this going forever.
            change = try await tries < 5 ? format.change(content, edit) : format.changeNow(content, edit)
            guard library?.documents.contains(where: { $0.session === session }) == true else { throw Problem(message: "\(document.id) was closed.") }
            session.finishTyping()
            if session.document == content { break }
        } while true
        guard !change.replacements.isEmpty else { return ToolResult("Nothing changed. The document already looks like this.") }
        perform([.replaceBlocks(change.replacements)], in: document)
        return ToolResult("Changed \(Self.label(document))." + Self.note(change.leftOut, besides: change.leftOutBefore))
    }

    /// Runs commands as one step to undo, and returns whether they changed anything.
    @discardableResult
    func perform(_ commands: [EditorCommand], in document: OpenDocument) -> Bool {
        let session = document.session, before = session.document
        session.performAsOneStep(named: "AI Edit") {
            for command in commands { session.perform(command) }
        }
        guard session.document != before else { return false }
        let after = session.document, old = before.paragraphs, new = after.paragraphs
        let first = zip(old, new).prefix { $0.paragraph == $1.paragraph && before.cellFormat(at: $0.location) == after.cellFormat(at: $1.location) }.count
        library?.didChange(document, at: new[min(first, new.count - 1)].range)
        return true
    }

    private func create(_ arguments: [String: JSON]) async throws -> ToolResult {
        let content = try await format.document(string("text", arguments))
        let name = arguments["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let document = library?.create(named: name.isEmpty ? "Untitled" : name, content.document) else { throw Problem(message: "tbird could not open a new document.") }
        return ToolResult("Opened \(Self.label(document)). It is not saved yet." + Self.note(content.leftOut))
    }

    // MARK: Arguments and answers

    func document(_ arguments: [String: JSON], isRequired: Bool) throws -> OpenDocument {
        let documents = library?.documents ?? []
        guard let id = arguments["document"]?.string else {
            if isRequired { throw Problem(message: "Say which document to change. list_documents has their ids.") }
            guard let front = documents.first else { throw Problem(message: "No documents are open.") }
            return front
        }
        guard let document = documents.first(where: { $0.id == id }) else { throw Problem(message: "\(id) is not open. list_documents shows what is.") }
        return document
    }

    private func string(_ name: String, _ arguments: [String: JSON]) throws -> String {
        guard let value = arguments[name]?.string else { throw Problem(message: "\(name) is missing.") }
        return value
    }

    static func label(_ document: OpenDocument) -> String { "\(document.id) (\(document.name))" }

    /// What the new text had that tbird cannot show, without what was reported about the old text.
    private static func note(_ leftOut: [LeftOutItem], besides known: [LeftOutItem] = []) -> String {
        let new = leftOut.filter { item in item.count > known.first { $0.name == item.name }?.count ?? 0 }
        return new.isEmpty ? "" : " tbird does not support this, and left it out: "
            + new.map { $0.name + ($0.note.map { " (\($0))" } ?? "") }.joined(separator: ", ") + "."
    }
}

/// Converts documents to and from the outside format, in the background.
private struct TextFormatConverter: Sendable {
    struct Change: Sendable {
        let replacements: [BlockReplacement]
        let leftOut: [LeftOutItem], leftOutBefore: [LeftOutItem]

        init(to document: RichDocument, shown: ImportedDocument, edited: ImportedDocument) {
            replacements = FormatMerge.changes(to: document, shown: shown.document, edited: edited.document)
            (leftOut, leftOutBefore) = (edited.leftOut, shown.leftOut)
        }
    }

    let read: @Sendable (Data) throws -> ImportedDocument
    let write: @Sendable (RichDocument) throws -> Data

    @concurrent func text(_ document: RichDocument) async throws -> String { String(decoding: try write(document), as: UTF8.self) }

    @concurrent func document(_ text: String) async throws -> ImportedDocument { try read(Data(text.utf8)) }

    /// `edit` gets the document as text, and returns the new text.
    @concurrent func change(_ document: RichDocument, _ edit: @Sendable (String) throws -> String) async throws -> Change {
        let old = try write(document), new = try edit(String(decoding: old, as: UTF8.self))
        async let shown = read(old)
        let edited = try read(Data(new.utf8))
        return Change(to: document, shown: try await shown, edited: edited)
    }

    /// The same, while everything else waits.
    func changeNow(_ document: RichDocument, _ edit: (String) throws -> String) throws -> Change {
        let old = try write(document), new = try edit(String(decoding: old, as: UTF8.self))
        return Change(to: document, shown: try read(old), edited: try read(Data(new.utf8)))
    }
}

private extension RichDocument {
    /// `nil` outside tables.
    func cellFormat(at location: ParagraphLocation) -> CellFormat? {
        guard case .cell(let block, let row, let column, _) = location else { return nil }
        return table(at: block)?.rows[row][column].format
    }
}
