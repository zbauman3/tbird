import AppKit
import Observation

/// Waits for the next key press, and takes it before anything else can, such as the menu bar.
@MainActor @Observable
final class KeyRecorder {
    /// The mapping that gets the key.
    private(set) var target: KeyMapping.ID?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var finish: (KeyCombination) -> Void = { _ in }

    func start(for target: KeyMapping.ID, finish: @escaping (KeyCombination) -> Void) {
        stop()
        self.target = target
        self.finish = finish
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            let isTaken = MainActor.assumeIsolated { self?.take(event) ?? false }
            return isTaken ? nil : event
        }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        monitor = nil
        observer = nil
        target = nil
    }

    /// Returns whether nothing else should get the event.
    func take(_ event: NSEvent) -> Bool {
        // A click somewhere else gives up, and still does what it does.
        guard event.type == .keyDown else {
            stop()
            return false
        }
        guard !event.isARepeat, let press = KeyCombination(event) else { return true }
        // Escape gives up, as everywhere. With other keys, it can be used.
        if press == KeyCombination("\u{1B}") {
            stop()
            return true
        }
        let finish = finish
        stop()
        finish(press)
        return true
    }
}
