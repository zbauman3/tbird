import AppKit
import DiagnosticLog
import EditorUI
import HelpCenter
import SoftwareUpdate

// AI apps start tbird this way. Then it is only a helper without windows, and never gets past this line.
if CommandLine.arguments.contains(AssistantHelper.argument) { AssistantHelper.run() }

let app = NSApplication.shared
app.setActivationPolicy(.regular)
// The first controller created becomes the shared one.
_ = DocumentController()
let about = AboutPanel(build: Diagnostics.build) {
    ["Voice model: \(VoiceModels.shared.chosen.title)"]
}
// Only published versions have one. It has to stay for as long as the menu.
let updater = SoftwareUpdater { error in
    Diagnostics.shared.log.add(AppEvent(title: "Update failed", message: error.localizedDescription, isError: true))
}
let help = HelpWindow(appName: "tbird")
MainMenu.install(
    in: app, appName: "tbird", about: about, updateItem: updater?.menuItem(), appItems: [AppSettings.window.menuItem(), AssistantAccess.shared.menuItem()], exportItems: Formats.exportItems(), shareItems: Formats.shareItems(),
    clipboardItems: Formats.clipboardItems(), editItems: [Shortcuts.menu.item()], voiceItems: VoiceMenu.items(),
    helpItems: [help.menuItem(), .separator(), Diagnostics.shared.exportItem()], developerItems: DeveloperTools.shared.items()
)
AppAppearance.apply()
ShadingFix.shared.start()
AssistantAccess.shared.startIfAllowed()
app.run()
