import AppKit
import SwiftUI

struct ButtonsPage: View {
    @State private var isOn = true

    var body: some View {
        Example("Standard", ".bordered") { Button("Button") {}.buttonStyle(.bordered) }
        Example("Prominent", ".borderedProminent") { Button("Button") {}.buttonStyle(.borderedProminent) }
        Example("Glass", ".glass") { Button("Button") {}.buttonStyle(.glass) }
        Example("Prominent glass", ".glassProminent") { Button("Button") {}.buttonStyle(.glassProminent) }
        Example("Borderless", ".borderless") { Button("Button") {}.buttonStyle(.borderless) }
        Example("Plain", ".plain") { Button("Button") {}.buttonStyle(.plain) }
        Example("Link", ".link") { Button("Button") {}.buttonStyle(.link) }
        Example("Bar button", ".accessoryBar") { Button("Button") {}.buttonStyle(.accessoryBar) }
        Example("Bar action", ".accessoryBarAction") { Button("Button") {}.buttonStyle(.accessoryBarAction) }
        Example("Destructive", "role: .destructive") { Button("Delete", role: .destructive) {} }
        Example("With an icon", "Label") {
            HStack {
                Button("Bold", systemImage: "bold") {}
                Button("Bold", systemImage: "bold") {}.labelStyle(.iconOnly)
            }
        }
        Example("Shapes", ".buttonBorderShape") {
            HStack {
                Button("Rounded") {}.buttonBorderShape(.roundedRectangle)
                Button("Capsule") {}.buttonBorderShape(.capsule)
                Button("Circle", systemImage: "mic") {}.labelStyle(.iconOnly).buttonBorderShape(.circle)
            }
            .buttonStyle(.bordered)
        }
        Example("Button that stays on", "Toggle, .button") { Toggle("Bold", systemImage: "bold", isOn: $isOn).toggleStyle(.button) }
        Example("Button group", "ControlGroup") {
            ControlGroup {
                Button("Back", systemImage: "chevron.left") {}
                Button("Forward", systemImage: "chevron.right") {}
            }
            .fixedSize()
        }
        Example("Help", "HelpLink") { HelpLink {} }
    }
}

struct ChoicesPage: View {
    @State private var isOn = true
    @State private var choice = "Left"
    @State private var several: Set<String> = ["Left"]
    private let choices = ["Left", "Center", "Right"]

    private var picker: some View {
        Picker("Align", selection: $choice) { ForEach(choices, id: \.self) { Text($0) } }.labelsHidden()
    }

    var body: some View {
        Example("Checkbox", "Toggle, .checkbox") { Toggle("Check spelling", isOn: $isOn).toggleStyle(.checkbox) }
        Example("Switch", "Toggle, .switch") { Toggle("Check spelling", isOn: $isOn).toggleStyle(.switch) }
        Example("Radio buttons", "Picker, .radioGroup") { picker.pickerStyle(.radioGroup) }
        Example("Pop-up button", "Picker, .menu") { picker.pickerStyle(.menu).fixedSize() }
        Example("Segmented control", "Picker, .segmented") { picker.pickerStyle(.segmented).fixedSize() }
        Example("Segments, several on", "NSSegmentedControl") {
            AppKitControl {
                let control = NSSegmentedControl(labels: ["B", "I", "U"], trackingMode: .selectAny, target: nil, action: nil)
                control.setSelected(true, forSegment: 0)
                return control
            }
            .fixedSize()
        }
        Example("Inline list of choices", "Picker, .inline") { picker.pickerStyle(.inline).fixedSize() }
        Example("Menu", "Menu") {
            Menu("Insert") {
                Button("Table", systemImage: "tablecells") {}
                Button("Link", systemImage: "link") {}
                Divider()
                Menu("More") { Button("Date") {} }
                Toggle("With spaces", isOn: $isOn)
            }
            .fixedSize()
        }
        Example("Button with a menu", "Menu, primaryAction") {
            Menu("Paste") { Button("Paste Without Format") {} } primaryAction: {}.fixedSize()
        }
        Example("Palette in a menu", "Picker, .palette") {
            Menu("Color") {
                Picker("Color", selection: $choice) {
                    ForEach(choices, id: \.self) { Label($0, systemImage: "circle.fill") }
                }
                .pickerStyle(.palette)
            }
            .fixedSize()
        }
        Example("Menu to right-click", ".contextMenu") {
            Text("Right-click here").padding(10).background(.quaternary, in: .rect(cornerRadius: 8)).contextMenu {
                Button("Cut") {}
                Button("Copy") {}
            }
        }
        Example("Combo box", "NSComboBox") {
            AppKitControl {
                let box = NSComboBox()
                box.addItems(withObjectValues: ["12", "14", "18", "24"])
                box.stringValue = "14"
                return box
            }
            .frame(width: 100)
        }
    }
}

struct TextPage: View {
    @State private var text = "Some text"
    @State private var password = "secret"

    var body: some View {
        Example("Text field", "TextField, .roundedBorder") { TextField("Name", text: $text).textFieldStyle(.roundedBorder).frame(width: 240) }
        Example("Square text field", "TextField, .squareBorder") { TextField("Name", text: $text).textFieldStyle(.squareBorder).frame(width: 240) }
        Example("Plain text field", "TextField, .plain") { TextField("Name", text: $text).textFieldStyle(.plain).frame(width: 240) }
        Example("Field that grows", "TextField, axis: .vertical") {
            TextField("Notes", text: $text, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder).frame(width: 240)
        }
        Example("Password", "SecureField") { SecureField("Password", text: $password).textFieldStyle(.roundedBorder).frame(width: 240) }
        Example("Search field", "NSSearchField") { AppKitControl { NSSearchField() }.frame(width: 240) }
        Example("Tokens", "NSTokenField") {
            AppKitControl {
                let field = NSTokenField()
                field.objectValue = ["Lake", "Summer"]
                return field
            }
            .frame(width: 240)
        }
        Example("Text area", "TextEditor") { TextEditor(text: $text).frame(width: 300, height: 80).border(.separator) }
    }
}

struct ValuesPage: View {
    @State private var value = 0.4
    @State private var count = 3
    @State private var color = Color.purple
    @State private var date = Date.now

    var body: some View {
        Example("Slider", "Slider") { Slider(value: $value).frame(width: 240) }
        Example("Slider with steps", "Slider, step:") { Slider(value: $value, in: 0...1, step: 0.2).frame(width: 240) }
        Example("Slider with labels", "Slider, minimumValueLabel:") {
            Slider(value: $value) { Text("Zoom") } minimumValueLabel: { Image(systemName: "minus.magnifyingglass") } maximumValueLabel: { Image(systemName: "plus.magnifyingglass") }
                .labelsHidden().frame(width: 240)
        }
        Example("Dial", "NSSlider, .circular") {
            AppKitControl {
                let dial = NSSlider(value: 0.4, minValue: 0, maxValue: 1, target: nil, action: nil)
                dial.sliderType = .circular
                return dial
            }
            .fixedSize()
        }
        Example("Stepper", "Stepper") { Stepper("Rows: \(count)", value: $count, in: 1...20) }
        Example("Color", "ColorPicker") { ColorPicker("Text color", selection: $color).fixedSize() }
        Example("Date, compact", "DatePicker, .compact") { DatePicker("Date", selection: $date).datePickerStyle(.compact).labelsHidden() }
        Example("Date, with stepper", "DatePicker, .stepperField") { DatePicker("Date", selection: $date).datePickerStyle(.stepperField).labelsHidden() }
        Example("Calendar and clock", "DatePicker, .graphical") { DatePicker("Date", selection: $date).datePickerStyle(.graphical).labelsHidden() }
        Example("Progress bar", "ProgressView, .linear") { ProgressView(value: value).frame(width: 240) }
        Example("Progress circle", "ProgressView, .circular") { ProgressView(value: value).progressViewStyle(.circular) }
        Example("Busy", "ProgressView()") { ProgressView() }
        Example("Gauge", "Gauge, .accessoryCircular") {
            Gauge(value: value) { Text("Level") } currentValueLabel: { Text(value, format: .percent.precision(.fractionLength(0))) }.gaugeStyle(.accessoryCircular)
        }
        Example("Capacity bar", "Gauge, .linearCapacity") { Gauge(value: value) { Text("Used") }.gaugeStyle(.linearCapacity).frame(width: 240) }
        Example("Level", "NSLevelIndicator") {
            AppKitControl {
                let level = NSLevelIndicator()
                level.levelIndicatorStyle = .discreteCapacity
                level.maxValue = 10
                level.warningValue = 7
                level.criticalValue = 9
                level.doubleValue = 6
                return level
            }
            .frame(width: 240)
        }
        Example("Rating", "NSLevelIndicator, .rating") {
            AppKitControl {
                let level = NSLevelIndicator()
                level.levelIndicatorStyle = .rating
                level.maxValue = 5
                level.doubleValue = 3
                level.isEditable = true
                return level
            }
            .fixedSize()
        }
    }
}
