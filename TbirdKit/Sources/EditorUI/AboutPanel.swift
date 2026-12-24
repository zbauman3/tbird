import AppKit

/// Which commit a build was made from, as `tools/record-build.sh` writes it down.
public struct BuildRecord: Decodable, Equatable, Sendable {
    /// Empty if the source was not in a git repository.
    public var commit: String
    /// The day of the commit, such as "2026-12-24".
    public var date: String?
    /// Whether files were changed after the commit.
    public var hasChanges: Bool?

    private enum CodingKeys: String, CodingKey {
        case commit = "Commit", date = "Date", hasChanges = "HasChanges"
    }

    public init(commit: String, date: String? = nil, hasChanges: Bool? = nil) {
        self.commit = commit
        self.date = date
        self.hasChanges = hasChanges
    }

    public init?(contentsOf url: URL?) {
        guard let url, let data = try? Data(contentsOf: url), let record = try? PropertyListDecoder().decode(Self.self, from: data) else { return nil }
        self = record
    }

    /// "a35b82e, 2026-12-24", or nothing if the commit is not known.
    public var summary: String? {
        guard !commit.isEmpty else { return nil }
        return [commit + (hasChanges == true ? " with changes" : ""), date].compactMap(\.self).joined(separator: ", ")
    }
}

/// The standard About window, with the build and other details below the version. They can be
/// selected and copied, to say exactly which copy of the app someone has.
@MainActor
public final class AboutPanel: NSObject {
    private let build: BuildRecord?
    private let details: @MainActor () -> [String]

    /// `details` are more lines to show, and are asked for each time.
    public init(build: BuildRecord?, details: @escaping @MainActor () -> [String] = { [] }) {
        self.build = build
        self.details = details
    }

    var lines: [String] {
        (build?.summary.map { ["Build \($0)"] } ?? []) + details()
    }

    var options: [NSApplication.AboutPanelOptionKey: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let credits = NSAttributedString(string: lines.joined(separator: "\n"), attributes: [
            .font: NSFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style,
        ])
        // An empty version leaves out the part in parentheses. It would only repeat the version.
        return [.credits: credits, .version: ""]
    }

    @objc public func show(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: options)
        NSApp.activate()
    }
}
