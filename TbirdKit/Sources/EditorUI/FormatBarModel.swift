import AppKit
import EditorCore
import Observation

/// What the format bar shows, and what its controls do. It knows nothing about how the bar looks.
///
/// Only values that really changed are set, because each one redraws the controls that show it.
@MainActor @Observable
final class FormatBarModel {
    static let systemFontName = "System Font"
    static let sizes = [9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32, 36, 48, 64, 72].map { $0.formatted() }

    let fonts = [systemFontName] + NSFontManager.shared.availableFontFamilies
    private(set) var fontName = systemFontName
    private(set) var fontSize = ""
    private(set) var paragraphStyle = NamedStyle.normal
    /// `nil` is the usual color.
    private(set) var textColor: DocumentColor?
    private(set) var highlight: DocumentColor?
    /// The buttons that are on.
    private(set) var active: Set<EditorCommand> = []
    /// The buttons that do not apply right now.
    private(set) var unavailable: Set<EditorCommand> = []
    /// How large the document looks, in percent.
    private(set) var zoom = 100

    /// The same as in the View menu.
    static let zoomLimits = percent(EditorViewController.zoomLevels.first!)...percent(EditorViewController.zoomLevels.last!)

    /// Commands with a button of their own. Menus look when they open.
    static let buttons = BarControl.all.compactMap(\.command)

    @ObservationIgnored private weak var editor: EditorViewController?
    @ObservationIgnored private let session: EditorSession
    /// When the values here were worked out.
    @ObservationIgnored private var shown: EditorSession.Moment?
    /// Counts how often menus had to look again. See `menuWillOpen`.
    private var openings = 0
    /// What the items of menus showed at that time: the document, and what could be pasted.
    @ObservationIgnored private var shownInMenus: (EditorSession.Moment, clipboard: Int)?

    init(editor: EditorViewController) {
        self.editor = editor
        session = editor.session
        session.observe { [weak self] _ in self?.update() }
        update()
        editor.zoomChanged = { [weak self] in self?.updateZoom() }
        updateZoom()
    }

    // MARK: State

    /// Looks for changes that the session does not report, such as a style copied in another window. This
    /// happens with every movement of the mouse, so it has to cost nothing.
    func updateIfNeeded() {
        if session.moment != shown { update() }
    }

    private func updateZoom() {
        guard let editor, Self.percent(editor.zoom) != zoom else { return }
        zoom = Self.percent(editor.zoom)
    }

    private static func percent(_ zoom: CGFloat) -> Int { Int((zoom * 100).rounded()) }

    var zoomText: String { (Double(zoom) / 100).formatted(.percent) }

    private func update() {
        shown = session.moment
        func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<FormatBarModel, Value>, _ value: Value) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.fontName, currentFont)
        set(\.fontSize, currentSize)
        set(\.paragraphStyle, session.firstParagraph.paragraph.format.style)
        set(\.textColor, session.visibleFormat.color)
        set(\.highlight, session.visibleFormat.highlight)
        set(\.active, Set(Self.buttons.filter(session.isActive)))
        set(\.unavailable, Set(Self.buttons.filter { !session.canPerform($0) }))
    }

    // These are for VoiceOver, with the names of the menus.

    var textColorName: String { textColor.map { Self.name(of: $0, in: NamedColor.text) } ?? "Automatic" }
    var highlightName: String { highlight.map { Self.name(of: $0, in: NamedColor.highlight) } ?? "None" }

    private static func name(of color: DocumentColor, in names: [NamedColor]) -> String {
        names.first { $0.color.hex == color.hex }?.name ?? "#" + color.hex
    }

    private var currentFont: String { session.visibleFormat.fontName ?? Self.systemFontName }
    private var currentSize: String { (session.visibleFormat.fontSize ?? 14).formatted() }

    /// Makes menus look at the document again. SwiftUI keeps the items of a menu that was open before, and updates
    /// them whenever something they show changes, even while it is closed. Following the document that way made each
    /// letter typed take 13 ms longer, so items only follow this.
    ///
    /// Every window hears about every menu, and looking takes up to 30 ms, so this does nothing if nothing happened.
    func menuWillOpen() {
        let now = (session.moment, clipboard: NSPasteboard.general.changeCount)
        if let shownInMenus, shownInMenus == now { return }
        shownInMenus = now
        openings += 1
    }

    // These are for the items of menus.

    func isCurrentFont(_ name: String) -> Bool {
        _ = openings
        return name == currentFont
    }

    func isCurrentSize(_ size: String) -> Bool {
        _ = openings
        return size == currentSize
    }

    func isActive(_ item: CommandList.Item) -> Bool {
        _ = openings
        return if case .command(let command) = item.job { session.isActive(command) } else { false }
    }

    func canRun(_ item: CommandList.Item) -> Bool {
        _ = openings
        switch item.job {
        case .command(let command): return session.canPerform(command)
        case .action(let action):
            let menuItem = NSMenuItem(title: item.title, action: action, keyEquivalent: "")
            return switch target(for: action) {
            case let target as any NSMenuItemValidation: target.validateMenuItem(menuItem)
            case let target as any NSUserInterfaceValidations: target.validateUserInterfaceItem(menuItem)
            case let target: target != nil
            }
        }
    }

    // MARK: Actions

    // The cursor goes back to the text first. That also finishes what was being typed into the bar.

    func focusText() { editor?.focusText() }

    func run(_ command: EditorCommand) {
        editor?.focusText()
        session.perform(command)
        // Even if nothing changed.
        update()
    }

    func run(_ item: CommandList.Item) {
        switch item.job {
        case .command(let command): run(command)
        case .action(let action): run(action)
        }
    }

    func run(_ action: Selector) {
        editor?.focusText()
        NSApp.sendAction(action, to: target(for: action), from: nil)
    }

    // These return what the box should show then, which is the old value if the new one makes no sense.

    /// The start of a name is enough: "geor" is Georgia. The first one in the list wins.
    func chooseFont(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        let match = fonts.first { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
            ?? (name.isEmpty ? nil : fonts.first { $0.range(of: name, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil })
        if let match { change(.fontName(match == Self.systemFontName ? nil : match)) } else { NSSound.beep() }
        editor?.focusText()
        return fontName
    }

    func chooseSize(_ text: String) -> String {
        if let size = try? Double(text, format: .number), size > 0 { change(.fontSize(size)) } else { NSSound.beep() }
        editor?.focusText()
        return fontSize
    }

    /// With or without a percent sign. What is too much or too little becomes the nearest limit.
    func chooseZoom(_ text: String) -> String {
        let number = text.replacing("%", with: "").trimmingCharacters(in: .whitespaces)
        if let percent = try? Double(number, format: .number), percent > 0 { setZoom(percent) } else { NSSound.beep() }
        editor?.focusText()
        return zoomText
    }

    /// Goes to the next 10 percent, so 113% becomes 120% or 110%.
    func stepZoom(_ direction: Direction) {
        editor?.focusText()
        setZoom(Double(direction == .forward ? (zoom / 10 + 1) * 10 : ((zoom + 9) / 10 - 1) * 10))
    }

    private func setZoom(_ percent: Double) {
        let percent = min(max(percent.rounded(), Double(Self.zoomLimits.lowerBound)), Double(Self.zoomLimits.upperBound))
        if Int(percent) != zoom { editor?.zoom = percent / 100 }
    }

    /// The boxes also send what they already show, and then the text keeps following its style.
    private func change(_ change: TextFormatChange) {
        if !session.isVisible(change) { session.perform(.formatText(change)) }
    }

    /// Always this window's document, even while a control in the bar has the keyboard.
    private func target(for action: Selector) -> AnyObject? {
        let candidates: [NSResponder?] = [editor?.textView, editor, NSApp]
        return candidates.lazy.compactMap { $0 }.first { $0.responds(to: action) }
    }
}
