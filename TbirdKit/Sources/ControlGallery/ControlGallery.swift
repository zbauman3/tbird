import AppKit
import SwiftUI

/// A window with a working example of every standard control, to choose from while designing. The controls
/// change nothing outside of it. Knows nothing about tbird.
@MainActor
public final class ControlGallery {
    private var window: NSWindow?

    public init() {}

    public func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: GalleryView()))
            window.title = "Control Gallery"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 900, height: 680))
            window.center()
            window.setFrameAutosaveName("ControlGallery")
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
    }
}

enum GalleryPage: String, CaseIterable, Identifiable {
    case buttons = "Buttons", choices = "Menus and Choices", text = "Text Entry", values = "Values and Progress"
    case containers = "Lists and Groups", popups = "Pop-ups and Dialogs", looks = "Text, Icons, and Colors"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .buttons: "button.horizontal"
        case .choices: "filemenu.and.selection"
        case .text: "character.cursor.ibeam"
        case .values: "slider.horizontal.3"
        case .containers: "list.bullet.rectangle"
        case .popups: "macwindow.on.rectangle"
        case .looks: "paintpalette"
        }
    }

    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .buttons: ButtonsPage()
        case .choices: ChoicesPage()
        case .text: TextPage()
        case .values: ValuesPage()
        case .containers: ContainersPage()
        case .popups: PopupsPage()
        case .looks: LooksPage()
        }
    }
}

struct GalleryView: View {
    @State private var page: GalleryPage? = .buttons
    @State private var size = ControlSize.regular
    @State private var isEnabled = true

    var body: some View {
        NavigationSplitView {
            List(GalleryPage.allCases, selection: $page) { Label($0.rawValue, systemImage: $0.symbol) }
                .navigationSplitViewColumnWidth(220)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { (page ?? .buttons).content }
                    .controlSize(size)
                    .disabled(!isEnabled)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle((page ?? .buttons).rawValue)
            .toolbar {
                Picker("Size", selection: $size) {
                    ForEach(Array(ControlSize.allCases), id: \.self) { Text(String(describing: $0).capitalized).tag($0) }
                }
                .help("The size of all controls")
                Toggle("Enabled", isOn: $isEnabled).toggleStyle(.checkbox).padding(.horizontal, 8).help("Turn off to see how controls look when they cannot be used")
            }
        }
    }
}

/// One control, with a name to ask for it by, and what it is called in code.
struct Example<Content: View>: View {
    let name: String, code: String
    @ViewBuilder let content: Content

    init(_ name: String, _ code: String, @ViewBuilder content: () -> Content) {
        self.name = name
        self.code = code
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(code).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .frame(width: 220, alignment: .leading)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        Divider()
    }
}

/// A control that only AppKit has.
struct AppKitControl<Control: NSControl>: NSViewRepresentable {
    let make: @MainActor () -> Control

    init(_ make: @escaping @MainActor () -> Control) { self.make = make }

    func makeNSView(context: Context) -> Control { make() }

    func updateNSView(_ view: Control, context: Context) {
        view.isEnabled = context.environment.isEnabled
        view.controlSize = switch context.environment.controlSize {
        case .mini: .mini
        case .small: .small
        case .large: .large
        case .extraLarge: .extraLarge
        default: .regular
        }
    }
}
