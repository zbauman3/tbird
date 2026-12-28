import BarControls
import SwiftUI
import Testing

@Test func lengthsFollowTheHeight() {
    let regular = BarScale()
    #expect(regular(14) == 14)
    let large = BarScale(height: 32)
    #expect(large(24) == 32)
    // Always whole points.
    #expect(large(14) == 19)
}

/// Every control is exactly as high as the scale says, so that they line up.
@MainActor
@Test(arguments: [24, 28, 32, 38, 44] as [CGFloat])
func controlsAreAsHighAsTheScale(height: CGFloat) {
    func measured(_ view: some View) -> CGFloat {
        NSHostingController(rootView: view.environment(\.barScale, BarScale(height: height))).sizeThatFits(in: CGSize(width: 1000, height: 0)).height
    }
    #expect(measured(Button {} label: { Image(systemName: "bold") }.buttonStyle(BarButtonStyle())) == height)
    for subject in [BarColorPicture.Subject.text, .highlight] {
        #expect(measured(Button {} label: { BarColorPicture(subject, color: .red) }.buttonStyle(BarButtonStyle())) == height)
    }
    #expect(measured(BarGroup { Button {} label: { Image(systemName: "bold") }.buttonStyle(BarButtonStyle()) }) == height)
    #expect(measured(Toggle(isOn: .constant(true)) { Image(systemName: "character.textbox") }.toggleStyle(BarToggleStyle())) == height)
    #expect(measured(BarPicker("Choice", selection: .constant(1), choices: [1, 2]) { "Choice \($0)" }) == height)
    #expect(measured(BarSwitch("Choice", selection: .constant(1), .init(1, title: "One", symbol: "pencil"), .init(2, title: "Two", symbol: "mic"))) == height)
    #expect(measured(ChoiceField(label: "Choice", value: "A", choices: ["A"], isChosen: { _ in true }, choose: { $0 }, cancel: {})) == height)
}
