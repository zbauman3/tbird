import AppKit
import EditorUI

let app = NSApplication.shared
app.setActivationPolicy(.regular)
MainMenu.install(in: app, appName: "tbird")
app.run()
