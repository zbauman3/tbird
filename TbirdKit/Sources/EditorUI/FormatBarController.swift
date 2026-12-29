import AppKit
import BarControls
import SwiftUI

/// Puts the format bar into a window, right below the title bar. Add it with `add(to:)`.
public final class FormatBarController: NSTitlebarAccessoryViewController {
    /// Room for the widest controls. In a window this narrow, the bar has several rows.
    static let minimumWidth: CGFloat = 420
    /// For new windows: at the smallest size, everything fits in one row, with room for the controls for voice.
    public static let usualWidth: CGFloat = 1220

    let model: FormatBarModel
    private weak var editor: EditorViewController?
    private let bar: NSHostingController<AnyView>
    private var measuredWidth: CGFloat = 0

    /// `leading` holds controls for features that the editor does not know. They come first.
    /// They should follow `barScale`, as everything in `BarControls` does.
    public convenience init(editor: EditorViewController, @ViewBuilder leading: () -> some View) {
        self.init(editor: editor, size: .shared, leading: leading)
    }

    init(editor: EditorViewController, size: FormatBarSizeSetting, @ViewBuilder leading: () -> some View) {
        self.editor = editor
        model = FormatBarModel(editor: editor)
        bar = NSHostingController(rootView: AnyView(EmptyView()))
        super.init(nibName: nil, bundle: nil)
        let content = SizedBar(setting: size) { FormatBar(model: model, leading: leading) }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] in self?.setHeight($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        bar.rootView = AnyView(content)
        layoutAttribute = .bottom
    }

    public convenience init(editor: EditorViewController) {
        self.init(editor: editor) { EmptyView() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Also gives the window an empty toolbar. In full screen, the system hides the title of a window that has none.
    /// With one, the title is part of the toolbar, which stays.
    public func add(to window: NSWindow) {
        let toolbar = NSToolbar(identifier: "Title")
        toolbar.allowsUserCustomization = false
        toolbar.allowsDisplayModeCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        window.addTitlebarAccessoryViewController(self)
    }

    public override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: Self.usualWidth, height: 36))
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.toolbar)
        container.setAccessibilityLabel("Format")
        // The window decides about the width, and `fitHeight` about the height.
        bar.sizingOptions = []
        bar.safeAreaRegions = []
        addChild(bar)
        bar.view.frame = container.bounds
        bar.view.autoresizingMask = [.width, .height]
        container.addSubview(bar.view)
        view = container
        fitHeight()
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        if view.frame.width != measuredWidth { fitHeight() }
    }

    /// Works out the height for a new width right away, so that the text moves together with the window. The bar also
    /// reports its height by itself, because its controls can change their size, such as when they come into a window.
    private func fitHeight() {
        measuredWidth = view.frame.width
        // The bar takes all the height it is offered, but never less than its controls need.
        setHeight(bar.sizeThatFits(in: CGSize(width: measuredWidth, height: 0)).height)
    }

    /// The title bar makes as much room as this view is high.
    private func setHeight(_ height: CGFloat) {
        let height = height.rounded(.up)
        // In full screen, the title bar hides, but these controls stay.
        fullScreenMinHeight = height
        if height != view.frame.height { view.setFrameSize(NSSize(width: view.frame.width, height: height)) }
    }

    // The bar looks for changes after each event, as a toolbar does.

    public override func viewDidAppear() {
        super.viewDidAppear()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidUpdate(_:)), name: NSWindow.didUpdateNotification, object: view.window
        )
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidOpen(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    public override func viewWillDisappear() {
        super.viewWillDisappear()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didUpdateNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    @objc private func windowDidUpdate(_ notification: Notification) { model.updateIfNeeded() }

    /// SwiftUI does not say which menu belongs to this bar, so this happens for any but the menu bar. A click can also
    /// open one in a window that is not the active one.
    @objc private func menuDidOpen(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, menu !== NSApp.mainMenu else { return }
        model.menuWillOpen()
        for list in BarControl.all.compactMap(\.menu) { list.addSpokenNames(to: menu) }
    }

    /// Lets menus reach the editor while a control in the bar has the keyboard.
    public override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        guard let editor else { return super.supplementalTarget(forAction: action, sender: sender) }
        return editor.responds(to: action) ? editor : super.supplementalTarget(forAction: action, sender: sender)
    }
}

/// Gives the bar the size that the user chose, also while its window is open.
private struct SizedBar<Bar: View>: View {
    let setting: FormatBarSizeSetting
    @ViewBuilder let bar: Bar

    var body: some View { bar.environment(\.barScale, setting.size.scale) }
}
