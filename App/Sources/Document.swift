import AppKit
import AppleSpeech
import EditorCore
import EditorUI
import KeyMapping
import SpeechInput
import UniformTypeIdentifiers
import VoiceCommands
import VoiceUI

/// A tbird document. `DocumentFile` defines the file format.
@objc(Document)
final class Document: NSDocument {
    private(set) lazy var session = EditorSession(undoManager: undoManager ?? UndoManager())

    /// Phrases typed in Help > Developer Tools > Simulate Speech.
    let transcriber = TypedTranscriber()
    /// The microphone. To use another speech-to-text engine, replace this.
    private let speech = {
        var settings = AppleTranscriber.Settings()
        settings.commandHints = VoiceHints.commands
        settings.textHints = VoiceHints.dictation
        settings.quickPhrases = VoiceControl.quickPhrases
        settings.handovers = [.text: VoiceControl.handovers(from: .dictation), .commands: VoiceControl.handovers(from: .command)]
        settings.wordsBeforeNames = VoiceControl.wordsBeforeNames
        return AppleTranscriber(settings: settings)
    }()
    private(set) lazy var voice = VoiceSession(
        editor: session, source: { [transcriber] in transcriber.transcribe() }, microphone: { [speech] in speech.transcribe() })

    private var importedName: String?
    /// Words in the file that the recognizer had not finished yet when it was saved.
    private var savedUnfinishedText: String?
    /// How often unfinished words counted as a change since then.
    private var unfinishedChanges = 0

    override class var autosavesInPlace: Bool { true }

    override func makeWindowControllers() {
        let content = DocumentViewController(session: session, clipboardFormats: Formats.pasted)
        content.addBottomBar(VoiceViews.bar(for: voice)) { [voice] in VoiceViews.needsBar(voice) }
        voice.runClipboardAction = { [weak editor = content.editor] action in
            guard let editor else { return false }
            return switch action {
            case .cut: editor.cutSelection()
            case .copy: editor.copySelection()
            case .copyPlain: editor.copySelection(withStyles: false)
            case .paste: editor.paste(withStyles: true)
            case .pastePlain: editor.paste(withStyles: false)
            }
        }
        voice.moveLine = { [weak editor = content.editor] in editor?.moveLine($0) ?? false }
        voice.showUnfinishedText = { [weak self, weak editor = content.editor] in
            editor?.showSpeech($0, replacing: $1)
            self?.noteUnfinishedText()
        }
        voice.recognitionChanged = { [speech] mode, isSpoken in speech.change(to: mode == .command ? .commands : .text, isSpoken: isSpoken) }
        voice.heardSpeech = { UserActivity.shared.declare() }
        Diagnostics.shared.recorder.follow(voice)
        voice.prepareReader = { try await VoiceModels.shared.reader() }
        let window = NSWindow(contentViewController: content)
        window.styleMask.insert(.fullSizeContentView)
        let bar = FormatBarController(editor: content.editor) { [weak self, voice] in
            VoiceControls(voice: voice) { self?.toggleListening(nil) } others: { KeyModeToggle(map: Shortcuts.map) }
        }
        Shortcuts.follow(content.editor, of: self)
        bar.add(to: window)
        window.setContentSize(NSSize(width: FormatBarController.usualWidth, height: 720))
        window.center()
        // A new window goes below and beside the one in front, so that it does not hide it.
        if let front = NSApp.orderedDocuments.lazy.compactMap(\.windowForSheet).first(where: \.isVisible), !front.styleMask.contains(.fullScreen) {
            window.cascadeTopLeft(from: front.cascadeTopLeft(from: .zero))
        }
        addWindowController(NSWindowController(window: window))
    }

    /// The file holds what is on screen. So when words appear or change, there is something to save. Once they
    /// are what the file has, there is not, such as after a command, which never becomes text.
    private func noteUnfinishedText() {
        if voice.unfinishedText == savedUnfinishedText {
            for _ in 0..<unfinishedChanges { updateChangeCount(.changeUndone) }
            unfinishedChanges = 0
        } else {
            updateChangeCount(.changeDone)
            unfinishedChanges += 1
        }
    }

    /// Fills a new document with imported content. Saving it makes a new `.tbird` file.
    func load(_ document: RichDocument, name: String) {
        session.replaceDocument(document)
        importedName = name
        displayName = name
        updateChangeCount(.changeDone)
    }

    /// Whether this is a new document with nothing in it, and nobody is about to put something there by voice.
    var isBlank: Bool {
        guard fileURL == nil, importedName == nil, !voice.isListening, windowForSheet?.attachedSheet == nil else { return false }
        session.finishTyping()
        return session.document.isEmpty
    }

    /// Closes this blank document, and puts the window of the one that was opened instead in its place.
    func giveWay(to other: NSDocument) {
        if let window = windowForSheet, let new = other.windowForSheet, new.tabGroup == nil || new.tabGroup !== window.tabGroup,
           !window.styleMask.contains(.fullScreen), !new.styleMask.contains(.fullScreen) {
            new.setFrame(window.frame, display: true)
        }
        // There is nothing to save, even if something was typed and deleted again.
        updateChangeCount(.changeCleared)
        close()
    }

    // An imported document keeps its name until it is saved, even if the app quits or crashes first. The name is
    // attached to the file that macOS keeps unsaved changes in, because that file always comes back.

    private static let importedNameAttribute = "com.zbauman3.tbird.imported-name"

    override func write(to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType, originalContentsURL: URL?) throws {
        try super.write(to: url, ofType: typeName, for: operation, originalContentsURL: originalContentsURL)
        if operation == .autosaveElsewhereOperation, let importedName { url.setExtendedAttribute(Self.importedNameAttribute, to: importedName) }
    }

    override func read(from url: URL, ofType typeName: String) throws {
        try super.read(from: url, ofType: typeName)
        guard let name = url.extendedAttribute(Self.importedNameAttribute) else { return }
        MainActor.assumeIsolated {
            importedName = name
            displayName = name
        }
    }

    /// Versions up to 0.2.1 kept the name in the state of the window.
    override func restoreState(with coder: NSCoder) {
        super.restoreState(with: coder)
        if fileURL == nil, importedName == nil, let name = coder.decodeObject(of: NSString.self, forKey: "ImportedName") {
            importedName = name as String
            displayName = importedName
            // Nothing may change before the next time.
            autosavedContentsFileURL?.setExtendedAttribute(Self.importedNameAttribute, to: name as String)
        }
    }

    /// Only one document hears the microphone. Otherwise, everything would be typed into all of them.
    @objc func toggleListening(_ sender: Any?) {
        guard !voice.isMicrophoneOn else { return voice.stopListening() }
        for case let other as Document in NSDocumentController.shared.documents where other !== self && other.voice.isMicrophoneOn {
            other.voice.stopListening()
        }
        voice.startListening(withMicrophone: true)
    }

    @objc func togglePause(_ sender: Any?) {
        if voice.isPaused { voice.resume() } else { voice.pause() }
    }

    @objc func useVoiceMode(_ sender: NSMenuItem) {
        if let mode = (sender.representedObject as? String).flatMap(VoiceMode.init) { voice.mode = mode }
    }

    override func close() {
        // A change now would make AppKit wait forever for the save that is just ending.
        voice.stopListening(isClosing: true)
        super.close()
    }

    /// The name without ".tbird", which it only has if the Finder shows extensions. "Letter v1.2" stays whole.
    private var baseName: String {
        let name: String = displayName, ending = ".tbird"
        return name.lowercased().hasSuffix(ending) ? String(name.dropLast(ending.count)) : name
    }

    /// Saves a copy in the format the menu item stands for.
    @objc func exportCopy(_ sender: Any?) {
        guard let converter = Formats.converter(for: sender), let write = converter.write, let window = windowForSheet else { return }
        session.endTyping()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(converter.typeIdentifier)].compactMap { $0 }
        panel.nameFieldStringValue = baseName + "." + converter.fileExtension
        panel.beginSheetModal(for: window) { [self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try write(session.document).write(to: url, options: .atomic)
            } catch {
                show(error)
            }
        }
    }

    /// Offers the system's ways to share a copy, such as Mail and AirDrop.
    @objc func shareCopy(_ sender: Any?) {
        guard let view = windowForSheet?.contentView else { return }
        session.endTyping()
        do {
            let converter = Formats.converter(for: sender)
            let data = try converter?.write?(session.document) ?? DocumentFile.data(for: session.document)
            // The folder is temporary. The system clears it after the other app has its copy.
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = baseName.replacingOccurrences(of: "/", with: "-")
            let file = folder.appending(path: name + "." + (converter?.fileExtension ?? "tbird"))
            try data.write(to: file)
            let top = NSRect(x: view.bounds.midX, y: view.safeAreaRect.maxY - 1, width: 1, height: 1)
            NSSharingServicePicker(items: [file]).show(relativeTo: top, of: view, preferredEdge: .minY)
        } catch {
            show(error)
        }
    }

    @objc func copyInFormat(_ sender: Any?) {
        guard let write = Formats.converter(for: sender)?.write,
              let data = try? write(session.document.content(in: session.selection)) else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
    }

    @objc func pasteFromFormat(_ sender: Any?) {
        guard let read = Formats.converter(for: sender)?.read, let text = NSPasteboard.general.string(forType: .string),
              let imported = try? read(Data(text.utf8)) else { return NSSound.beep() }
        if imported.leftOut.isEmpty || ImportScreen.confirmPaste(imported.leftOut) {
            session.perform(.insertContent(imported.document))
        }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copyInFormat(_:)): return !session.selection.isEmpty
        case #selector(toggleListening(_:)):
            menuItem.title = voice.isMicrophoneOn ? "Stop Listening" : "Start Listening"
            return true
        case #selector(togglePause(_:)):
            menuItem.title = voice.isPaused ? "Resume Listening" : "Pause Listening"
            return voice.isListening
        case #selector(useVoiceMode(_:)):
            menuItem.state = menuItem.representedObject as? String == voice.mode.rawValue ? .on : .off
            return true
        case #selector(pasteFromFormat(_:)): return NSPasteboard.general.availableType(from: [.string]) != nil
        default: return super.validateMenuItem(menuItem)
        }
    }

    private func show(_ error: any Error) {
        guard let windowForSheet else { return }
        presentError(error, modalFor: windowForSheet, delegate: nil, didPresent: nil, contextInfo: nil)
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        session.endTyping()
        guard let info = printInfo.copy() as? NSPrintInfo else { throw CocoaError(.featureUnsupported) }
        info.dictionary().addEntries(from: printSettings)
        let operation = DocumentPrinter.operation(for: session.document, printInfo: info)
        operation.jobTitle = baseName
        operation.printPanel.options.formUnion([.showsPaperSize, .showsOrientation])
        return operation
    }

    override func data(ofType typeName: String) throws -> Data {
        session.endTyping()
        // Quitting saves first, and tells the app later. So words that were just said have to be in the file
        // without being in the document.
        savedUnfinishedText = voice.unfinishedText
        unfinishedChanges = 0
        return try DocumentFile.data(for: voice.documentOnScreen)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let document = try DocumentFile.document(from: data)
        // AppKit calls this on the main thread because concurrent reading is off by default.
        MainActor.assumeIsolated {
            session.replaceDocument(document)
            // After going back to an older version, nothing counts as a change anymore.
            savedUnfinishedText = nil
            unfinishedChanges = 0
        }
    }
}

/// Small pieces of text that belong to a file, but not to its contents.
extension URL {
    fileprivate func setExtendedAttribute(_ name: String, to value: String) {
        let data = Array(value.utf8)
        setxattr(path(percentEncoded: false), name, data, data.count, 0, 0)
    }

    fileprivate func extendedAttribute(_ name: String) -> String? {
        let path = path(percentEncoded: false), size = getxattr(path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = [UInt8](repeating: 0, count: size)
        return getxattr(path, name, &data, size, 0, 0) == size ? String(decoding: data, as: UTF8.self) : nil
    }
}
