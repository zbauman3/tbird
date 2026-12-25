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
@MainActor
public final class DocumentTools {
    weak var library: (any DocumentLibrary)?
    private let read: @Sendable (Data) throws -> ImportedDocument
    private let write: @Sendable (RichDocument) throws -> Data

    /// `format` has to be a text format that can be read and written.
    public init(library: any DocumentLibrary, format: DocumentConverter) {
        guard let read = format.read, let write = format.write else { preconditionFailure("\(format.title) cannot be read and written") }
        self.library = library
        self.read = read
        self.write = write
    }

    public func call(_ call: ToolCall) -> ToolResult {
        do {
            switch call.name {
            case "list_documents": return list()
            case "read_document": return try read(call.arguments)
            case "read_selection": return try readSelection(call.arguments)
            case "edit_document": return try edit(call.arguments)
            case "rewrite_document": return try rewrite(call.arguments)
            case "read_formatting": return try readFormatting(call.arguments)
            case "format_document": return try format(call.arguments)
            case "create_document": return try create(call.arguments)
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

    private func list() -> ToolResult {
        let documents = library?.documents ?? []
        if documents.isEmpty { return ToolResult("No documents are open.") }
        return ToolResult(documents.enumerated().map { index, document in
            "\(document.id): \(document.name) (\(TextStatistics(document.session.document.text).words) words\(index == 0 ? ", in front" : ""))"
        }.joined(separator: "\n"))
    }

    private func read(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: false)
        let lines = try text(document.session.document).split(separator: "\n", omittingEmptySubsequences: false)
        let first = max(arguments["first_line"]?.int ?? 1, 1), count = max(arguments["line_count"]?.int ?? lines.count, 1)
        guard lines.contains(where: { !$0.isEmpty }) else { return ToolResult("\(Self.label(document)) is empty.") }
        guard first <= lines.count else { throw Problem(message: "The document only has \(lines.count) lines.") }
        let part = lines[(first - 1)...].prefix(count)
        let range = part.count < lines.count ? " Lines \(first) to \(first + part.count - 1) of \(lines.count):" : ""
        return ToolResult("\(Self.label(document)).\(range)", part.joined(separator: "\n"))
    }

    private func readSelection(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: false), session = document.session
        guard session.selection.isEmpty else {
            return ToolResult("Selected in \(Self.label(document)):", try text(session.document.content(in: session.selection)))
        }
        let paragraph = session.document.content(in: session.selectedParagraphs[0].range)
        return ToolResult("Nothing is selected in \(Self.label(document)). The cursor is in this paragraph:", try text(paragraph))
    }

    // MARK: Changing

    private func edit(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: true)
        let old = try string("old_text", arguments), new = try string("new_text", arguments)
        let before = try text(document.session.document)
        guard !old.isEmpty else { throw Problem(message: "old_text is empty. To fill an empty document, use rewrite_document.") }
        let count = before.ranges(of: old).count
        guard count > 0 else {
            throw Problem(message: "old_text is not in the document. The user may have changed it. Read the document again, and copy the text exactly, with its marks.")
        }
        guard count == 1 || arguments["replace_all"]?.bool == true else {
            throw Problem(message: "old_text is in the document \(count) times. Add text around it so that it fits one place, or set replace_all.")
        }
        return try change(document, from: before, to: before.replacing(old, with: new))
    }

    private func rewrite(_ arguments: [String: JSON]) throws -> ToolResult {
        let document = try document(arguments, isRequired: true)
        return try change(document, from: text(document.session.document), to: string("text", arguments))
    }

    private func change(_ document: OpenDocument, from old: String, to new: String) throws -> ToolResult {
        let shown = try read(Data(old.utf8)), edited = try read(Data(new.utf8))
        let changes = FormatMerge.changes(to: document.session.document, shown: shown.document, edited: edited.document)
        guard !changes.isEmpty else { return ToolResult("Nothing changed. The document already looks like this.") }
        perform([.replaceBlocks(changes)], in: document)
        return ToolResult("Changed \(Self.label(document))." + Self.note(edited.leftOut, besides: shown.leftOut))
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

    private func create(_ arguments: [String: JSON]) throws -> ToolResult {
        let content = try read(Data(string("text", arguments).utf8))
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

    private func text(_ document: RichDocument) throws -> String { String(decoding: try write(document), as: UTF8.self) }

    static func label(_ document: OpenDocument) -> String { "\(document.id) (\(document.name))" }

    /// What the new text had that tbird cannot show, without what was reported about the old text.
    private static func note(_ leftOut: [LeftOutItem], besides known: [LeftOutItem] = []) -> String {
        let new = leftOut.filter { item in item.count > known.first { $0.name == item.name }?.count ?? 0 }
        return new.isEmpty ? "" : " tbird does not support this, and left it out: "
            + new.map { $0.name + ($0.note.map { " (\($0))" } ?? "") }.joined(separator: ", ") + "."
    }
}

private extension RichDocument {
    /// `nil` outside tables.
    func cellFormat(at location: ParagraphLocation) -> CellFormat? {
        guard case .cell(let block, let row, let column, _) = location else { return nil }
        return table(at: block)?.rows[row][column].format
    }
}
