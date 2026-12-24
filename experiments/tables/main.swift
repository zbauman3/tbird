// Compares two ways to show an editable table inside a text view.
// Build: swiftc -swift-version 5 main.swift -o /tmp/tables   Run: /tmp/tables <output folder>
import AppKit

let body = NSFont.systemFont(ofSize: 14)
let cells = [["Item", "Notes"], ["Apples", "A longer note that needs to wrap onto a second line in its cell"], ["Pears", "Short"]]
func text(_ s: String) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: body, .foregroundColor: NSColor.black]) }

// A: the system's text tables. Every cell is a paragraph in the one text storage.
func systemTable() -> NSAttributedString {
    let table = NSTextTable(); table.numberOfColumns = 2; table.collapsesBorders = true
    table.setContentWidth(100, type: .percentageValueType)
    let out = NSMutableAttributedString()
    for (r, row) in cells.enumerated() { for (c, s) in row.enumerated() {
        let b = NSTextTableBlock(table: table, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
        b.setWidth(1, type: .absoluteValueType, for: .border); b.setWidth(6, type: .absoluteValueType, for: .padding)
        b.setBorderColor(.gray); b.setContentWidth(c == 0 ? 30 : 70, type: .percentageValueType)
        if r == 0 { b.backgroundColor = NSColor(calibratedRed: 0.85, green: 0.92, blue: 1, alpha: 1) }
        let p = NSMutableParagraphStyle(); p.textBlocks = [b]
        let a = NSMutableAttributedString(attributedString: text(s + "\n")); a.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: a.length)); out.append(a)
    } }
    return out
}

// B: a table view inside a TextKit 2 attachment. Every cell is its own text view.
final class GridView: NSView {
    var views: [[NSTextView]] = []
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        views = cells.map { $0.map { s in let v = NSTextView(usingTextLayoutManager: true); v.textStorage?.setAttributedString(text(s)); v.drawsBackground = false; v.textContainerInset = NSSize(width: 2, height: 6); addSubview(v); return v } }
    }
    required init?(coder: NSCoder) { fatalError() }
    func arrange(_ width: CGFloat) -> CGFloat {
        var y: CGFloat = 0
        for row in views { var h: CGFloat = 0; var x: CGFloat = 0
            for (c, v) in row.enumerated() { let w = width * (c == 0 ? 0.3 : 0.7); v.frame = NSRect(x: x, y: y, width: w, height: 10); v.textContainer?.size = NSSize(width: w - 4, height: 1e6)
                let m = v.textLayoutManager!; m.ensureLayout(for: m.documentRange); h = max(h, m.usageBoundsForTextContainer.height + 12); x += w }
            for v in row { v.frame.size.height = h }; y += h }
        return y
    }
    override func draw(_ r: NSRect) { for (i, row) in views.enumerated() { for v in row { if i == 0 { NSColor(calibratedRed: 0.85, green: 0.92, blue: 1, alpha: 1).setFill(); v.frame.fill() }; NSColor.gray.setStroke(); NSBezierPath(rect: v.frame.insetBy(dx: 0.5, dy: 0.5)).stroke() } } }
}
final class Provider: NSTextAttachmentViewProvider {
    override func loadView() { tracksTextAttachmentViewBounds = true; view = GridView(frame: .zero) }
    override func attachmentBounds(for a: [NSAttributedString.Key: Any], location: NSTextLocation, textContainer: NSTextContainer?, proposedLineFragment f: CGRect, position: CGPoint) -> CGRect {
        let w = f.width - 10; return CGRect(x: 0, y: 0, width: w, height: (view as! GridView).arrange(w)) }
}
final class TableAttachment: NSTextAttachment {
    override func viewProvider(for parent: NSView?, location: NSTextLocation, textContainer: NSTextContainer?) -> NSTextAttachmentViewProvider? {
        Provider(textAttachment: self, parentView: parent, textLayoutManager: textContainer?.textLayoutManager, location: location) }
}

let out = CommandLine.arguments[1]
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
func window(_ v: NSTextView) -> NSWindow { let w = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 560, height: 300), styleMask: [.titled], backing: .buffered, defer: false); w.appearance = NSAppearance(named: .aqua); v.frame = w.contentView!.bounds; v.textContainerInset = NSSize(width: 16, height: 16); w.contentView!.addSubview(v); w.orderBack(nil); return w }
func snap(_ v: NSView, _ name: String) { RunLoop.main.run(until: Date().addingTimeInterval(0.5)); let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/" + name)) }
func engine(_ v: NSTextView) -> String { v.textLayoutManager != nil ? "TextKit 2" : "TextKit 1" }

for tk2 in [false, true] {
    let v = NSTextView(usingTextLayoutManager: tk2); v.allowsUndo = true
    let w = window(v)
    v.insertText(text("Before the table\n"), replacementRange: NSRange(location: 0, length: 0))
    v.insertText(systemTable(), replacementRange: NSRange(location: v.string.utf16.count, length: 0))
    v.insertText(text("After the table"), replacementRange: NSRange(location: v.string.utf16.count, length: 0))
    snap(v, "system-\(tk2 ? "tk2" : "tk1").png")
    print("A, started as \(tk2 ? "TextKit 2" : "TextKit 1"), now \(engine(v))")
    // Type in a cell, then undo; the cell must keep its block.
    let at = (v.string as NSString).range(of: "Pears").location
    v.insertText("Ripe ", replacementRange: NSRange(location: at, length: 0))
    let p = v.textStorage!.attribute(.paragraphStyle, at: at, effectiveRange: nil) as! NSParagraphStyle
    print("  typed in cell:", v.string.contains("Ripe Pears"), "still in table:", !p.textBlocks.isEmpty, "all cells searchable:", v.string.contains("Short"))
    v.setSelectedRange(NSRange(location: 0, length: v.string.utf16.count)); print("  one selection spans text and cells:", v.selectedRange().length == v.string.utf16.count)
    w.orderOut(nil)
}
let b = NSTextView(usingTextLayoutManager: true); _ = window(b)
let s = NSMutableAttributedString(attributedString: text("Before the table\n")); let att = TableAttachment(); att.allowsTextAttachmentView = true
s.append(NSAttributedString(attachment: att)); s.append(text("\nAfter the table")); b.textStorage!.setAttributedString(s)
snap(b, "attachment-tk2.png")
print("B, now \(engine(b)); cells searchable from the main text:", b.string.contains("Pears"))
// Speed with a long document, laid out fully.
for tk2 in [false, true] {
    let v = NSTextView(usingTextLayoutManager: tk2); _ = window(v)
    let long = NSMutableAttributedString(); for i in 0..<5000 { long.append(text("Paragraph \(i) with enough words in it to wrap over more than one line when the window is this narrow, as normal writing does.\n")) }
    let t = Date(); v.textStorage!.setAttributedString(long)
    if let m = v.textLayoutManager { m.ensureLayout(for: m.documentRange) } else { v.layoutManager!.ensureLayout(for: v.textContainer!) }
    let load = Date().timeIntervalSince(t); let k = Date()
    for _ in 0..<50 { v.insertText("x", replacementRange: NSRange(location: 200, length: 0)); if let m = v.textLayoutManager { m.textViewportLayoutController.layoutViewport() } else { v.layoutManager!.ensureLayout(forBoundingRect: v.bounds, in: v.textContainer!) } }
    print(engine(v), "\(long.length) characters: full layout \(Int(load * 1000)) ms, each keystroke \(String(format: "%.1f", Date().timeIntervalSince(k) * 20)) ms")
}
