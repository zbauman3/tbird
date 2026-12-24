import AppKit
import Testing
@testable import EditorUI

@MainActor
struct AboutPanelTests {
    @Test func namesTheCommitAndWhetherFilesWereChanged() {
        #expect(BuildRecord(commit: "a35b82e", date: "2026-12-24", hasChanges: false).summary == "a35b82e, 2026-12-24")
        #expect(BuildRecord(commit: "a35b82e", date: "2026-12-24", hasChanges: true).summary == "a35b82e with changes, 2026-12-24")
        #expect(BuildRecord(commit: "").summary == nil)
    }

    @Test func readsWhatTheBuildScriptWrites() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(BuildRecord(contentsOf: url) == nil)
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardizedFileURL
        let script = try Process.run(root.appending(path: "tools/record-build.sh"), arguments: [url.path])
        script.waitUntilExit()
        #expect(script.terminationStatus == 0)
        #expect(BuildRecord(contentsOf: url) != nil)
    }

    @Test func listsDetailsBelowTheBuild() {
        let model = NSMutableString(string: "Laya")
        let panel = AboutPanel(build: BuildRecord(commit: "a35b82e")) { ["Voice model: \(model)"] }
        #expect(panel.lines == ["Build a35b82e", "Voice model: Laya"])
        model.setString("Keywords Only")
        #expect(panel.lines.last == "Voice model: Keywords Only")
        #expect(AboutPanel(build: nil).lines.isEmpty)
    }
}
