import SwiftUI

struct ContainersPage: View {
    private struct Row: Identifiable {
        let id: String, day: String
    }

    @State private var selection: String? = "Bread"
    @State private var isOpen = true
    @State private var isOn = true
    @State private var tab = 0
    private let rows = [Row(id: "Bread", day: "Monday"), Row(id: "Water", day: "Tuesday"), Row(id: "Sweater", day: "Friday")]

    var body: some View {
        Example("List", "List, .inset") { List(rows, selection: $selection) { Text($0.id) }.listStyle(.inset).frame(width: 260, height: 100) }
        Example("Striped, bordered list", "List, .bordered") {
            List(rows, selection: $selection) { Text($0.id) }.listStyle(.bordered(alternatesRowBackgrounds: true)).frame(width: 260, height: 100)
        }
        Example("Sidebar list", "List, .sidebar") {
            List(selection: $selection) { Section("To bring") { ForEach(rows) { Label($0.id, systemImage: "bag").badge(2) } } }
                .listStyle(.sidebar).frame(width: 260, height: 130)
        }
        Example("Table", "Table") {
            Table(rows, selection: $selection) {
                TableColumn("Thing", value: \.id)
                TableColumn("Day", value: \.day)
            }
            .frame(width: 340, height: 120)
        }
        Example("Box", "GroupBox") { GroupBox("Spelling") { Toggle("Check while typing", isOn: $isOn).padding(6) } }
        Example("Section that folds", "DisclosureGroup") {
            DisclosureGroup("More options", isExpanded: $isOpen) { Toggle("Check grammar", isOn: $isOn) }.frame(width: 260)
        }
        Example("Settings form", "Form, .grouped") {
            Form {
                Section("Writing") {
                    Toggle("Check spelling", isOn: $isOn)
                    LabeledContent("Words", value: "1,204")
                }
            }
            .formStyle(.grouped).frame(width: 360, height: 150)
        }
        Example("Tabs", "TabView") {
            TabView(selection: $tab) {
                Tab("General", systemImage: "gear", value: 0) { Text("General settings") }
                Tab("Voice", systemImage: "mic", value: 1) { Text("Voice settings") }
            }
            .frame(width: 340, height: 120)
        }
        Example("Split view", "HSplitView") {
            HSplitView {
                Text("Left").frame(minWidth: 80, maxWidth: .infinity, maxHeight: .infinity)
                Text("Right").frame(minWidth: 80, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: 340, height: 70).border(.separator)
        }
        Example("Nothing here yet", "ContentUnavailableView") {
            ContentUnavailableView("No Headings", systemImage: "list.bullet.indent", description: Text("Headings appear here.")).frame(width: 340, height: 170)
        }
    }
}

struct PopupsPage: View {
    @State private var showsAlert = false
    @State private var showsDialog = false
    @State private var showsSheet = false
    @State private var showsPopover = false

    var body: some View {
        Example("Popover", ".popover") {
            Button("Show Popover") { showsPopover = true }.popover(isPresented: $showsPopover) { Text("It points at its button.").padding() }
        }
        Example("Alert", ".alert") {
            Button("Show Alert") { showsAlert = true }.alert("Delete this table?", isPresented: $showsAlert) {
                Button("Delete", role: .destructive) {}
                Button("Cancel", role: .cancel) {}
            } message: { Text("You can undo this.") }
        }
        Example("Confirmation", ".confirmationDialog") {
            Button("Show Confirmation") { showsDialog = true }.confirmationDialog("Which version do you want to keep?", isPresented: $showsDialog) {
                Button("Mine") {}
                Button("Theirs") {}
            }
        }
        Example("Sheet", ".sheet") {
            Button("Show Sheet") { showsSheet = true }.sheet(isPresented: $showsSheet) {
                VStack(spacing: 16) {
                    Text("A sheet belongs to its window.")
                    Button("Done") { showsSheet = false }.keyboardShortcut(.defaultAction)
                }
                .padding(32)
            }
        }
        Example("Tooltip", ".help") { Text("Rest the pointer here").padding(10).background(.quaternary, in: .rect(cornerRadius: 8)).help("This is a tooltip") }
    }
}

struct LooksPage: View {
    private let fonts: [(String, Font)] = [
        ("Large Title", .largeTitle), ("Title", .title), ("Title 2", .title2), ("Title 3", .title3), ("Headline", .headline), ("Body", .body),
        ("Callout", .callout), ("Subheadline", .subheadline), ("Footnote", .footnote), ("Caption", .caption),
    ]
    private let colors: [(String, Color)] = [
        ("Accent", .accentColor), ("Red", .red), ("Orange", .orange), ("Yellow", .yellow), ("Green", .green), ("Mint", .mint), ("Teal", .teal), ("Cyan", .cyan),
        ("Blue", .blue), ("Indigo", .indigo), ("Purple", .purple), ("Pink", .pink), ("Brown", .brown), ("Gray", .gray),
    ]
    private let materials: [(String, Material)] = [("Ultra thin", .ultraThin), ("Thin", .thin), ("Regular", .regular), ("Thick", .thick), ("Bar", .bar)]
    private let symbols = ["mic", "mic.fill", "waveform", "wand.and.sparkles", "bold", "list.bullet", "checklist", "tablecells", "link", "highlighter", "textformat.size"]

    var body: some View {
        Example("Text styles", ".font") { VStack(alignment: .leading) { ForEach(fonts, id: \.0) { Text($0.0).font($0.1) } } }
        Example("Text strength", ".foregroundStyle") {
            VStack(alignment: .leading) {
                Text("Primary")
                Text("Secondary").foregroundStyle(.secondary)
                Text("Tertiary").foregroundStyle(.tertiary)
                Text("Quaternary").foregroundStyle(.quaternary)
            }
        }
        Example("Colors", "Color") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], alignment: .leading) {
                ForEach(colors, id: \.0) { name, color in
                    VStack {
                        Circle().fill(color).frame(width: 28, height: 28)
                        Text(name).font(.caption)
                    }
                }
            }
        }
        Example("Icons (SF Symbols)", "Image(systemName:)") { HStack(spacing: 14) { ForEach(symbols, id: \.self) { Image(systemName: $0).help($0) } }.font(.title2) }
        Example("Icon with text", "Label") { Label("Listening", systemImage: "mic.fill") }
        Example("See-through backgrounds", "Material") {
            HStack { ForEach(materials, id: \.0) { Text($0.0).font(.caption).padding(10).background($0.1, in: .rect(cornerRadius: 8)) } }
                .padding(16).background(LinearGradient(colors: [.purple, .orange], startPoint: .leading, endPoint: .trailing), in: .rect(cornerRadius: 12))
        }
        Example("Glass", ".glassEffect") {
            HStack {
                Text("Regular").padding(12).glassEffect()
                Text("Clear").padding(12).glassEffect(.clear)
                Text("Tinted").padding(12).glassEffect(.regular.tint(.purple))
            }
            .padding(16).background(LinearGradient(colors: [.blue, .green], startPoint: .leading, endPoint: .trailing), in: .rect(cornerRadius: 12))
        }
    }
}
