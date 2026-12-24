import AppKit
import EditorUI

let app = NSApplication.shared
app.setActivationPolicy(.regular)
// The first controller created becomes the shared one.
_ = DocumentController()
MainMenu.install(
    in: app, appName: "tbird", exportItems: Formats.exportItems(), shareItems: Formats.shareItems(),
    clipboardItems: Formats.clipboardItems(), voiceItems: VoiceMenu.items(),
    developerItems: DeveloperTools.shared.items()
)
AppAppearance.apply()
app.run()
