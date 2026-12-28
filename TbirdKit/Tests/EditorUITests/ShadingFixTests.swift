import AppKit
import Testing
@testable import EditorUI

/// macOS leaves windows gray unless they are drawn again while the brightness of the display changes (ADR-0047).
@MainActor
struct ShadingFixTests {
    private final class Display { var brightness: CGFloat = 1.2 }

    private let display = Display()
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)

    init() {
        window.isReleasedWhenClosed = false
        window.contentView?.wantsLayer = true
    }

    /// Starts the fix for the window, and returns it with a way to see its layers on that window.
    private func start() throws -> (fix: ShadingFix, layers: () -> [CALayer]) {
        let content = try #require(window.contentView?.layer), before = content.sublayers ?? []
        let fix = ShadingFix(brightness: { [display] in [display.brightness] }, windows: { [window] in [window] }, pause: 0.05)
        fix.start()
        return (fix, { (content.sublayers ?? []).filter { layer in !before.contains { $0 === layer } } })
    }

    private func change(to brightness: CGFloat) {
        display.brightness = brightness
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApplication.shared)
    }

    @Test func aWindowIsDrawnAgainWithEachChange() async throws {
        window.orderBack(nil)
        defer { window.close() }
        let (fix, layers) = try start()
        #expect(layers().isEmpty)

        change(to: 1.1)
        let layer = try #require(layers().first)
        let opacity = layer.opacity
        // The title bar turns gray, too.
        let content = try #require(window.contentView)
        #expect(content.convert(layer.frame, to: nil) == NSRect(origin: .zero, size: window.frame.size))
        #expect(try #require(layer.backgroundColor).alpha < 0.002)

        change(to: 1)
        #expect(layers().count == 1)
        #expect(layer.opacity != opacity)

        // Nothing stays behind, and taking the layer away draws the window with its final colors.
        for _ in 0..<200 where !layers().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(layers().isEmpty)
        withExtendedLifetime(fix) {}
    }

    @Test func otherChangesOfTheScreensDoNothing() throws {
        window.orderBack(nil)
        defer { window.close() }
        let (fix, layers) = try start()
        change(to: 1.2)
        #expect(layers().isEmpty)
        withExtendedLifetime(fix) {}
    }

    @Test func aClosedWindowIsLeftAlone() throws {
        let (fix, layers) = try start()
        change(to: 1)
        #expect(layers().isEmpty)
        withExtendedLifetime(fix) {}
    }
}
