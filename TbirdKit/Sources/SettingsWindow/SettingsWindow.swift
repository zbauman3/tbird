import AppKit
import SwiftUI

/// One page of the Settings window, with a button of its own at the top. The view decides about its size.
@MainActor
public struct SettingsPane {
    /// Remembers which page was open, so do not change it.
    public let id: String
    let title: String, symbol: String
    let content: AnyView

    /// `symbol` is the name of an SF Symbol. With `showHelp`, the page has the round help button of macOS in its corner.
    public init(id: String, title: String, symbol: String, showHelp: (() -> Void)? = nil, @ViewBuilder content: () -> some View) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.content = AnyView(VStack(alignment: .trailing, spacing: 0) {
            content()
            if let showHelp { HelpLink(action: showHelp).padding([.horizontal, .bottom], 20) }
        })
    }
}

/// The window that every Mac app has for its settings: a button for each page at the top, the name of the page as the
/// title, and changes that count right away. Knows nothing about what is in it.
@MainActor
public final class SettingsWindow: NSObject {
    private let panes: [SettingsPane]
    private let store: UserDefaults
    private var window: NSWindow?

    public init(panes: [SettingsPane], store: UserDefaults = .standard) {
        self.panes = panes
        self.store = store
    }

    /// For the app menu, with the name and the shortcut that settings have in every Mac app.
    public func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Settings…", action: #selector(show(_:)), keyEquivalent: ",")
        item.target = self
        // A menu item does not keep its target.
        item.representedObject = self
        return item
    }

    @objc public func show(_ sender: Any?) {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: SettingsTabs(panes: panes, store: store))
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        // It belongs to no document, so it does not become a tab of one.
        window.tabbingMode = .disallowed
        window.center()
        window.setFrameAutosaveName("Settings")
        return window
    }
}

/// Shows the pages, and opens the last one again.
final class SettingsTabs: NSTabViewController {
    private static let setting = "SettingsPane"
    private let store: UserDefaults

    init(panes: [SettingsPane], store: UserDefaults) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        // A fade would show both pages at once, at different sizes.
        transitionOptions = []
        for pane in panes {
            let page = NSHostingController(rootView: pane.content)
            page.sizingOptions = .preferredContentSize
            page.title = pane.title
            let item = NSTabViewItem(viewController: page)
            item.identifier = pane.id
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            addTabViewItem(item)
        }
        if let last = panes.firstIndex(where: { $0.id == store.string(forKey: Self.setting) }) { selectedTabViewItemIndex = last }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        fitWindow()
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        // Also called while the pages are added.
        guard isViewLoaded, view.window != nil else { return }
        store.set(tabViewItem?.identifier as? String, forKey: Self.setting)
        fitWindow()
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        fitWindow()
    }

    /// Makes the window as big as the page. Its top edge stays where it is, as in other apps.
    private func fitWindow() {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex), let page = tabViewItems[selectedTabViewItemIndex].viewController,
              let window = view.window else { return }
        window.title = page.title ?? ""
        let size = page.preferredContentSize
        guard size.width > 0, size.height > 0, window.contentLayoutRect.size != size else { return }
        var frame = window.frame
        frame.size.width += size.width - window.contentLayoutRect.width
        frame.size.height += size.height - window.contentLayoutRect.height
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true)
    }
}
