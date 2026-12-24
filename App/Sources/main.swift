import AppKit
import EditorUI

let app = NSApplication.shared
app.setActivationPolicy(.regular)
// The first controller created becomes the shared one.
_ = DocumentController()
let about = AboutPanel(build: BuildRecord(contentsOf: Bundle.main.url(forResource: "Build", withExtension: "plist"))) {
    ["Voice model: \(VoiceModels.shared.chosen.title)"]
}
MainMenu.install(
    in: app, appName: "tbird", about: about, exportItems: Formats.exportItems(), shareItems: Formats.shareItems(),
    clipboardItems: Formats.clipboardItems(), voiceItems: VoiceMenu.items(),
    developerItems: DeveloperTools.shared.items()
)
AppAppearance.apply()
app.run()
