import AppKit
import EditorCore

/// The second row of controls, below the toolbar. It holds ways to copy and paste and the Format
/// menu's items that the toolbar has no room for, and hides along with the toolbar.
final class FormatBar: NSSplitViewItemAccessoryViewController {
    private let session: EditorSession
    private weak var editor: EditorViewController?
    private(set) var buttons: [(button: NSButton, command: EditorCommand)] = []
    private(set) var menus: [NSPopUpButton] = []
    private let weightMenu = NSPopUpButton()
    private var shown: EditorSession.Moment?

    init(editor: EditorViewController) {
        self.editor = editor
        session = editor.session
        super.init(nibName: nil, bundle: nil)
        session.observe { [weak self] _ in self?.showFormat() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        weightMenu.menu = CommandMenus.weight()
        weightMenu.bezelStyle = .accessoryBar
        weightMenu.toolTip = "Weight"
        weightMenu.setAccessibilityLabel("Weight")
        menus.append(weightMenu)

        let clipboard = editor.map { [pullDown(CommandMenus.clipboard(for: $0.textView), "doc.on.clipboard")] } ?? []
        let groups: [[NSView]] = [
            clipboard,
            [
                fontsButton(),
                button("Smaller", "textformat.size.smaller", .changeFontSize(by: -1)),
                button("Bigger", "textformat.size.larger", .changeFontSize(by: 1)),
            ],
            [weightMenu],
            [
                button("Superscript", "textformat.superscript", .toggle(.superscript), staysOn: true),
                button("Subscript", "textformat.subscript", .toggle(.subscript), staysOn: true),
                button("Small Caps", "textformat.size", .toggle(.smallCaps), staysOn: true),
            ],
            [
                pullDown(CommandMenus.letterSpacing(), "textformat.characters.arrow.left.and.right"),
                pullDown(CommandMenus.capitalization(), "characters.uppercase"),
            ],
            [
                button("Copy Style", "eyedropper", .copyFormat),
                button("Paste Style", "paintbrush", .pasteFormat),
                button("Clear Formatting", "eraser", .formatText(.clear)),
            ],
        ]
        let row = NSStackView(views: groups.map { views in
            let group = NSStackView(views: views)
            group.spacing = 2
            return group
        })
        row.spacing = 14
        row.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.toolbar)
        row.setAccessibilityLabel("Format")
        row.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: container.topAnchor),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
        ])
        view = container
        showFormat()
    }

    // The bar looks for changes after each event, as a toolbar does. The session does not report
    // everything that matters here, such as a style copied in another window.

    override func viewDidAppear() {
        super.viewDidAppear()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidUpdate(_:)), name: NSWindow.didUpdateNotification, object: view.window
        )
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        // Hiding the bar must not stop it from noticing that the toolbar is back.
        if !isHidden { NotificationCenter.default.removeObserver(self, name: NSWindow.didUpdateNotification, object: nil) }
    }

    @objc private func windowDidUpdate(_ notification: Notification) {
        if let toolbar = (notification.object as? NSWindow)?.toolbar, isHidden == toolbar.isVisible {
            isHidden = !toolbar.isVisible
        }
        // This happens with every movement of the mouse, so it has to cost nothing.
        if !isHidden, session.moment != shown { showFormat() }
    }

    /// Updates the controls to match the selection.
    func showFormat() {
        shown = session.moment
        for (button, command) in buttons {
            let isEnabled = session.canPerform(command), state: NSControl.StateValue = session.isActive(command) ? .on : .off
            if button.isEnabled != isEnabled { button.isEnabled = isEnabled }
            if button.state != state { button.state = state }
        }
        let weight = FontWeight.allCases.firstIndex(of: session.visibleFormat.fontWeight ?? .regular) ?? 0
        if weightMenu.indexOfSelectedItem != weight { weightMenu.selectItem(at: weight) }
    }

    @objc private func runButton(_ sender: NSButton) {
        guard let command = buttons.first(where: { $0.button === sender })?.command else { return }
        session.perform(command)
        editor?.focusText()
        showFormat()
    }

    // MARK: Controls

    private func button(_ title: String, _ symbol: String, _ command: EditorCommand, staysOn: Bool = false) -> NSButton {
        let button = symbolButton(title, symbol, target: self, action: #selector(runButton(_:)))
        button.setButtonType(staysOn ? .pushOnPushOff : .momentaryPushIn)
        buttons.append((button, command))
        return button
    }

    private func fontsButton() -> NSButton {
        symbolButton("Show Fonts", "textformat", target: NSFontManager.shared, action: #selector(NSFontManager.orderFrontFontPanel(_:)))
    }

    private func symbolButton(_ title: String, _ symbol: String, target: AnyObject, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageOnly
        button.bezelStyle = .accessoryBar
        button.toolTip = title
        button.setAccessibilityLabel(title)
        return button
    }

    private func pullDown(_ menu: NSMenu, _ symbol: String) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        // The first item of a pull-down menu is what the button itself shows.
        let face = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        face.image = NSImage(systemSymbolName: symbol, accessibilityDescription: menu.title)
        menu.insertItem(face, at: 0)
        button.menu = menu
        button.imagePosition = .imageOnly
        button.bezelStyle = .accessoryBar
        button.toolTip = menu.title
        button.setAccessibilityLabel(menu.title)
        menus.append(button)
        return button
    }
}
