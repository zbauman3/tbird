import AppKit
import EditorCore
import EditorUI
import SwiftUI

/// The Help window: a list of articles, and the chosen one beside it. The editor shows them, so they look and work like
/// documents that nobody can change.
@MainActor
public final class HelpWindow: NSObject {
    private let appName: String
    private let articles: [HelpArticle]
    private var window: NSWindow?

    public init(appName: String, articles: [HelpArticle] = HelpArticle.all) {
        self.appName = appName
        self.articles = articles
    }

    /// For the Help menu, with the name and the shortcut that help has in every Mac app.
    public func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "\(appName) Help", action: #selector(show(_:)), keyEquivalent: "?")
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

    /// Opens the window with a certain article, such as from the help button of a settings page.
    public func open(_ article: HelpArticle) {
        show(nil)
        (window?.contentViewController as? HelpViewController)?.model.chosen = article.id
    }

    func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: HelpViewController(articles: articles))
        window.title = "\(appName) Help"
        window.styleMask.insert(.fullSizeContentView)
        // Gives the title bar its usual height above a sidebar.
        let toolbar = NSToolbar(identifier: "Help")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        // Just wide enough for the list and a full line of text.
        window.setContentSize(NSSize(width: 972, height: 720))
        window.center()
        window.setFrameAutosaveName("Help")
        window.isReleasedWhenClosed = false
        // It belongs to no document, so it does not become a tab of one.
        window.tabbingMode = .disallowed
        return window
    }
}

extension HelpWindow: NSToolbarDelegate {
    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
}

@MainActor @Observable
final class HelpModel {
    let articles: [HelpArticle]
    var chosen: HelpArticle.ID? { didSet { if chosen != oldValue { choiceChanged() } } }
    @ObservationIgnored var choiceChanged: () -> Void = {}

    init(articles: [HelpArticle]) {
        self.articles = articles
        chosen = articles.first?.id
    }
}

final class HelpViewController: NSSplitViewController {
    let model: HelpModel
    private(set) var reader: EditorViewController?

    init(articles: [HelpArticle]) {
        model = HelpModel(articles: articles)
        super.init(nibName: nil, bundle: nil)
        let list = NSHostingController(rootView: HelpList(model: model))
        list.sizingOptions = []
        let sidebar = NSSplitViewItem(sidebarWithViewController: list)
        sidebar.minimumThickness = 180
        // There is no other way to the articles.
        sidebar.canCollapse = false
        sidebar.maximumThickness = 320
        addSplitViewItem(sidebar)
        model.choiceChanged = { [weak self] in self?.showArticle() }
        showArticle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Each article gets a new view, so that it starts at the top.
    private func showArticle() {
        guard let article = model.articles.first(where: { $0.id == model.chosen }) else { return }
        let reader = EditorViewController(session: EditorSession(document: article.document, isReadOnly: true))
        self.reader = reader
        if splitViewItems.count > 1 { removeSplitViewItem(splitViewItems[1]) }
        let item = NSSplitViewItem(viewController: reader)
        item.minimumThickness = 420
        addSplitViewItem(item)
    }

    /// Lets Find, Zoom, and Copy reach the article while the list has the keyboard.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        reader.flatMap { $0.supplementalTarget(forAction: action, sender: sender) ?? ($0.responds(to: action) ? $0 : nil) }
            ?? super.supplementalTarget(forAction: action, sender: sender)
    }
}

struct HelpList: View {
    @Bindable var model: HelpModel

    var body: some View {
        List(model.articles, selection: $model.chosen) { Text($0.title) }
            .listStyle(.sidebar)
            .accessibilityLabel("Articles")
    }
}
