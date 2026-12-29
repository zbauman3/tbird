import BarControls
import SwiftUI

/// Turns the mode on and off from a bar of controls.
public struct KeyModeToggle: View {
    @Bindable var map: KeyMap

    public init(map: KeyMap) { self.map = map }

    public var body: some View {
        Toggle(isOn: $map.isOn) {
            Image(systemName: map.isOn ? "keyboard.fill" : "keyboard")
                .foregroundStyle(map.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .toggleStyle(BarToggleStyle())
        .help(map.isOn ? "Shortcut mode is on: keys only run your shortcuts. Click to type again." : "Shortcut mode: keys run your shortcuts instead of typing")
        .accessibilityLabel("Shortcut Mode")
    }
}
