import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
@Suite struct WritingAreaTests {
    @Test func theColumnFillsNarrowWindows() {
        #expect(WritingArea.column(inWidth: 500) == 0...500)
        #expect(WritingArea.column(inWidth: 792) == 0...792)
        #expect(WritingArea.column(inWidth: 992) == 100...892)
    }

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func onlyTheSidesAreDarker(appearance: NSAppearance.Name) throws {
        let view = EditorTextView(session: EditorSession())
        view.appearance = NSAppearance(named: appearance)
        view.frame = NSRect(x: 0, y: 0, width: 1200, height: 100)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        func brightness(_ x: Int) throws -> CGFloat {
            let color = try #require(image.colorAt(x: x * image.pixelsWide / 1200, y: image.pixelsHigh - 5)?.usingColorSpace(.sRGB))
            return color.brightnessComponent
        }
        let page = try brightness(600)
        #expect(try brightness(220) == page && brightness(980) == page)
        #expect(try brightness(100) < page - 0.03 && brightness(1100) < page - 0.03)
    }

    @Test func theColumnStaysInTheMiddleWhenZooming() {
        let editor = EditorViewController(session: EditorSession())
        let window = NSWindow(contentViewController: editor)
        window.setContentSize(NSSize(width: 1120, height: 720))
        window.layoutIfNeeded()
        let scrollView = editor.view as! NSScrollView
        let before = editor.zoom
        defer { editor.zoom = before }
        for zoom in [1.1, 2, 0.5] {
            editor.zoom = zoom
            #expect(abs(editor.textView.frame.width - scrollView.contentView.bounds.width) < 1)
            #expect(scrollView.contentView.bounds.minX == 0)
        }
    }

    /// A new window once opened with the text off center when the last one was zoomed in.
    @Test func newWindowsOpenZoomedInTheMiddle() {
        let before = EditorSettings.store.object(forKey: "Zoom")
        defer { EditorSettings.store.set(before, forKey: "Zoom") }
        EditorSettings.store.set(1.1, forKey: "Zoom")
        let content = DocumentViewController(session: EditorSession()), editor = content.editor
        let window = NSWindow(contentViewController: content)
        window.styleMask.insert(.fullSizeContentView)
        window.setContentSize(NSSize(width: 1120, height: 720))
        window.orderBack(nil)
        defer { window.close() }
        window.layoutIfNeeded()
        let clip = (editor.view as! NSScrollView).contentView
        #expect(editor.zoom == 1.1)
        #expect(abs(editor.textView.frame.width - clip.bounds.width) < 1)
    }
}
