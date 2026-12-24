import AppKit
import EditorCore

/// Lays a document out on paper, for printing and PDF files.
@MainActor
public enum DocumentPrinter {
    public static let converter = DocumentConverter(
        title: "PDF",
        typeIdentifier: "com.adobe.pdf",
        fileExtension: "pdf",
        write: { document in try MainActor.assumeIsolated { try pdf(for: document) } }
    )

    public static func operation(for document: RichDocument, printInfo: NSPrintInfo) -> NSPrintOperation {
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        return NSPrintOperation(view: PageView(document, width: PageView.textWidth(printInfo)), printInfo: printInfo)
    }

    static func pdf(for document: RichDocument) throws -> Data {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        guard let info = NSPrintInfo.shared.copy() as? NSPrintInfo else { throw CocoaError(.fileWriteUnknown) }
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = file
        let operation = operation(for: document, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run() else { throw CocoaError(.fileWriteUnknown) }
        return try Data(contentsOf: file)
    }
}

/// The whole document in one tall view, which the print system cuts into pages between lines.
private final class PageView: NSTextView {
    private let storage = NSTextStorage()

    static func textWidth(_ info: NSPrintInfo) -> CGFloat { max(info.paperSize.width - info.leftMargin - info.rightMargin, 72) }

    init(_ document: RichDocument, width: CGFloat) {
        let layoutManager = EditorLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 10), textContainer: container)
        // Paper is always white.
        appearance = NSAppearance(named: .aqua)
        isVerticallyResizable = true
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let renderer = DocumentRenderer()
        for block in renderer.blocks(of: document) { storage.append(renderer.render(block)) }
        fit(width)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func fit(_ width: CGFloat) {
        setFrameSize(NSSize(width: width, height: frame.height))
        if let textContainer { layoutManager?.ensureLayout(for: textContainer) }
        sizeToFit()
    }

    /// Follows the paper size and direction chosen in the print panel.
    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        if let info = NSPrintOperation.current?.printInfo { fit(Self.textWidth(info)) }
        return super.knowsPageRange(range)
    }
}
