import SwiftUI

/// A text field between a minus and a plus button. All of it looks like one control. The buttons repeat while they
/// are held down.
///
/// Return uses what was typed. Escape, or going elsewhere, brings the old value back.
public struct StepField: View {
    /// A button at one end.
    public struct Step {
        let label: String, isEnabled: Bool, run: () -> Void

        public init(label: String, isEnabled: Bool, run: @escaping () -> Void) {
            self.label = label
            self.isEnabled = isEnabled
            self.run = run
        }
    }

    let label: String
    let value: String
    let less: Step, more: Step
    /// Called with what was typed. Returns what the field should show afterwards.
    let choose: (String) -> String
    /// Leaves the field without a change.
    let cancel: () -> Void

    public init(label: String, value: String, less: Step, more: Step, choose: @escaping (String) -> String, cancel: @escaping () -> Void) {
        self.label = label
        self.value = value
        self.less = less
        self.more = more
        self.choose = choose
        self.cancel = cancel
    }

    public var body: some View {
        FieldBox(label: label, value: value, alignment: .center, choose: choose, cancel: cancel) {
            StepButton(step: less, symbol: "minus")
        } trailing: {
            StepButton(step: more, symbol: "plus")
        }
    }
}

private struct StepButton: View {
    let step: StepField.Step, symbol: String
    @Environment(\.barScale) private var scale

    var body: some View {
        Button(action: step.run) { Image(systemName: symbol).font(.system(size: scale(11), weight: .medium)) }
            .buttonStyle(BarButtonStyle(minWidth: 24))
            .buttonRepeatBehavior(.enabled)
            .disabled(!step.isEnabled)
            .help(step.label)
            .accessibilityLabel(step.label)
    }
}
