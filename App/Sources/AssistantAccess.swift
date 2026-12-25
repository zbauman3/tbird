import AppKit
import DiagnosticLog
import DocumentTools
import EditorCore
import MCPServer

/// Lets AI apps on this Mac, such as Claude, use the open documents. It is off until the user turns it on
/// in tbird > AI Access.
@MainActor
final class AssistantAccess: NSObject, NSMenuItemValidation, DocumentLibrary {
    static let shared = AssistantAccess()
    private static let setting = "AssistantAccess"

    private lazy var tools = DocumentTools(library: self, format: Formats.assistant)
    private lazy var host = ToolHost(at: AssistantHelper.socket) { [weak self] call in
        await self?.tools.call(call) ?? .error("tbird is closing.")
    }
    private let ids = NSMapTable<Document, NSString>.weakToStrongObjects()
    private var lastID = 0

    private var isAllowed: Bool {
        get { UserDefaults.standard.bool(forKey: Self.setting) }
        set { UserDefaults.standard.set(newValue, forKey: Self.setting) }
    }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(stop), name: NSApplication.willTerminateNotification, object: nil)
    }

    func startIfAllowed() {
        guard isAllowed else { return }
        do {
            try host.start()
        } catch {
            Diagnostics.shared.log.add(AppEvent(title: "AI access did not start", message: error.localizedDescription, isError: true))
        }
    }

    @objc private func stop() { host.stop() }

    // MARK: Documents

    var documents: [OpenDocument] {
        NSApp.orderedDocuments.compactMap { ($0 as? Document).map(open) }
    }

    func create(named name: String, _ content: RichDocument) -> OpenDocument? {
        (try? (NSDocumentController.shared as? DocumentController)?.create(content, name: name)).map(open)
    }

    func fontFamily(named name: String) -> String? {
        NSFontManager.shared.availableFontFamilies.first { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    func didChange(_ document: OpenDocument, at range: Range<Int>) {
        let changed = NSApp.orderedDocuments.lazy.compactMap { $0 as? Document }.first { $0.session === document.session }
        changed?.showNote("An AI app changed this document", about: range)
    }

    private func open(_ document: Document) -> OpenDocument {
        let id = ids.object(forKey: document) ?? {
            lastID += 1
            let id = "document-\(lastID)" as NSString
            ids.setObject(id, forKey: document)
            return id
        }()
        return OpenDocument(id: id as String, name: document.displayName, session: document.session)
    }

    // MARK: Menu

    func menuItem() -> NSMenuItem {
        let menu = NSMenu(title: "AI Access")
        menu.items = [
            item("Let AI Apps Use Open Documents", #selector(toggle(_:))), .separator(),
            item("Add to Claude Desktop…", #selector(addToClaude(_:))), item("Copy Setup for Claude Code", #selector(copyCodeSetup(_:))),
        ]
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggle(_:)) { item.state = isAllowed ? .on : .off }
        return true
    }

    @objc private func toggle(_ sender: Any?) {
        if isAllowed {
            isAllowed = false
            stop()
        } else {
            allow()
        }
    }

    /// Asks the user first. Returns whether AI apps may use documents now.
    @discardableResult
    private func allow() -> Bool {
        if isAllowed { return true }
        let alert = NSAlert()
        alert.messageText = "Let AI apps use your open documents?"
        alert.informativeText = "AI apps that you set up, such as Claude, can then read and change every document that is open in tbird. "
            + "What they read leaves this Mac. You can undo each change, and turn this off at any time."
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        isAllowed = true
        startIfAllowed()
        return true
    }

    /// Opens the extension in the app. Claude shows what it is, and asks before it installs it.
    @objc private func addToClaude(_ sender: Any?) {
        guard let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop"),
              let file = Bundle.main.url(forResource: "tbird", withExtension: "mcpb") else {
            return show("Claude is not on this Mac", "Get the Claude app from claude.com/download, open it once, and then try again.")
        }
        guard allow() else { return }
        NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in self.show("Claude could not open the extension", message) }
        }
    }

    @objc private func copyCodeSetup(_ sender: Any?) {
        guard allow() else { return }
        let program = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let quoted = "'" + program.replacingOccurrences(of: "'", with: "'\\''") + "'"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("claude mcp add --scope user tbird -- \(quoted) \(AssistantHelper.argument)", forType: .string)
        show("The command for Claude Code is on the clipboard", "Paste it into Terminal and press Return. New Claude Code sessions can then use tbird.")
    }

    private func show(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
