import AppKit

/// Keeps windows from turning gray for a while, which is a fault of macOS (ADR-0047). Call `start()` once at launch.
///
/// Many displays can show some things brighter than white. How bright changes when a menu opens or an app such as the
/// Finder comes to the front, and changes back about 15 seconds after that is over. Meanwhile, macOS darkens every
/// window in which something fades, as the text cursor always does. After that, only the parts that change get their
/// right color back. So for that time, a layer over each window changes along. Nobody can see it, but macOS draws
/// everything again.
@MainActor
public final class ShadingFix {
    public static let shared = ShadingFix(brightness: { NSScreen.screens.map(\.maximumExtendedDynamicRangeColorComponentValue) }, windows: { NSApp.windows })

    private let brightness: () -> [CGFloat]
    private let windows: () -> [NSWindow]
    private let pause: TimeInterval
    private var last: [CGFloat] = []
    private var layers: [ObjectIdentifier: CALayer] = [:]
    private var end: Timer?

    /// `brightness` is how much brighter than white each display can be right now. Once it was the same for `pause`
    /// seconds, the change is over.
    init(brightness: @escaping () -> [CGFloat], windows: @escaping () -> [NSWindow], pause: TimeInterval = 0.5) {
        self.brightness = brightness
        self.windows = windows
        self.pause = pause
    }

    public func start() {
        // The system only tells about changes to those who have asked for the value.
        last = brightness()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensDidChange(_:)), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// Comes many times during one change, and also for other reasons, such as a new display.
    @objc private func screensDidChange(_ notification: Notification) {
        let now = brightness()
        guard now != last else { return }
        last = now
        withoutAnimation { windows().filter(\.isVisible).forEach(redraw) }
        end?.invalidate()
        let timer = Timer(timeInterval: pause, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finish() } }
        // Also while a menu is open or the mouse button is down.
        RunLoop.main.add(timer, forMode: .common)
        end = timer
    }

    private func redraw(_ window: NSWindow) {
        guard let content = window.contentView, let parent = content.layer else { return }
        let layer = layers[ObjectIdentifier(window)] ?? CALayer()
        layers[ObjectIdentifier(window)] = layer
        if layer.superlayer !== parent { parent.addSublayer(layer) }
        // Above everything, and also over the title bar, because the system skips what is hidden.
        layer.zPosition = 1000
        layer.frame = content.superview.map { content.convert($0.bounds, from: $0) } ?? content.bounds
        // Too little to change any color, but not nothing, which the system would skip, too.
        layer.backgroundColor = CGColor(gray: 0, alpha: 0.001)
        layer.opacity = layer.opacity == 1 ? 0.5 : 1
    }

    /// Taking the layers away draws everything one last time.
    private func finish() {
        withoutAnimation { layers.values.forEach { $0.removeFromSuperlayer() } }
        layers = [:]
        end = nil
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
