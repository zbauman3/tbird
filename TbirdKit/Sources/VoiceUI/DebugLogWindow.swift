import AppKit
import DiagnosticLog
import SwiftUI
import VoiceCommands

/// A developer tool that shows the diagnostic log live, and the words that are being heard.
@MainActor
public final class DebugLogWindow {
    private let recorder: VoiceRecorder
    private var window: NSWindow?

    public init(recorder: VoiceRecorder) { self.recorder = recorder }

    public func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    /// Asks where to save everything as one file.
    public func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "tbird Debug Log \(Date.now.formatted(.iso8601.year().month().day())).json"
        panel.message = "The file has recent voice commands, but no recordings, dictated text, or documents."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try recorder.log.exported().write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: DebugLogView(recorder: recorder, export: { [weak self] in self?.export() })))
        window.title = "Debug Log"
        window.setContentSize(NSSize(width: 860, height: 560))
        window.center()
        window.setFrameAutosaveName("DebugLog")
        window.isReleasedWhenClosed = false
        // It belongs to no document, so it does not become a tab of one.
        window.tabbingMode = .disallowed
        return window
    }
}

/// One line of the log.
enum DebugLogRow: Identifiable, Hashable {
    case attempt(Attempt)
    case event(AppEvent)

    var id: UUID {
        switch self {
        case .attempt(let attempt): attempt.id
        case .event(let event): event.id
        }
    }

    var date: Date {
        switch self {
        case .attempt(let attempt): attempt.date
        case .event(let event): event.date
        }
    }

    private var searchText: [String] {
        switch self {
        case .attempt(let attempt): [attempt.input, attempt.message, attempt.result] + attempt.details.values
        case .event(let event): [event.title, event.message ?? ""]
        }
    }

    /// The newest first. Problems can be older than the last commands, because they have their own list.
    @MainActor
    static func rows(of log: DiagnosticLog, onlyProblems: Bool, search: String) -> [DebugLogRow] {
        let attempts = onlyProblems ? log.problems.flatMap(\.failures) : log.attempts
        let events = onlyProblems ? log.events.filter(\.isError) : log.events
        let search = search.trimmingCharacters(in: .whitespaces)
        return (attempts.map(DebugLogRow.attempt) + events.map(DebugLogRow.event))
            .filter { row in search.isEmpty || row.searchText.contains { $0.localizedStandardContains(search) } }
            .sorted { $0.date > $1.date }
    }
}

struct DebugLogView: View {
    let recorder: VoiceRecorder
    let export: () -> Void
    @State private var onlyProblems = false
    @State private var search = ""
    @State private var selection: UUID?

    init(recorder: VoiceRecorder, export: @escaping () -> Void, selected: UUID? = nil) {
        self.recorder = recorder
        self.export = export
        _selection = State(initialValue: selected)
    }

    var body: some View {
        let rows = DebugLogRow.rows(of: recorder.log, onlyProblems: onlyProblems, search: search)
        VStack(spacing: 0) {
            HStack {
                Toggle("Problems Only", isOn: $onlyProblems)
                Spacer()
                TextField("Search", text: $search, prompt: Text("Search"))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                Button("Export…", action: export)
            }
            .padding(10)
            Divider()
            HearingView(voice: recorder.listening)
            Divider()
            if let failure = recorder.log.failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).padding(8)
                Divider()
            }
            HSplitView {
                List(rows, selection: $selection) { DebugLogRowView(row: $0) }
                    .overlay {
                        if rows.isEmpty {
                            ContentUnavailableView(search.isEmpty ? "Nothing Yet" : "No Results", systemImage: "text.magnifyingglass")
                        }
                    }
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                ScrollView {
                    if let row = rows.first(where: { $0.id == selection }) {
                        DebugLogDetails(row: row, log: recorder.log).padding(14)
                    } else {
                        Text("Select an entry to see its details.").foregroundStyle(.secondary).padding(14)
                    }
                }
                .frame(minWidth: 260, idealWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 620, minHeight: 360)
    }
}

/// What is being heard right now. None of this is kept.
private struct HearingView: View {
    let voice: VoiceSession?

    var body: some View {
        HStack {
            if let voice {
                Image(systemName: voice.isPaused ? "pause.circle.fill" : voice.isMicrophoneOn ? "mic.fill" : "keyboard").foregroundStyle(.tint)
                Text(voice.isPaused ? "Paused" : voice.mode.title).fontWeight(.semibold)
                if let words = voice.unfinishedWords {
                    Text(words + "…").italic()
                } else if let phrase = voice.lastPhrase {
                    Text("“\(phrase)”").foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "mic.slash").foregroundStyle(.secondary)
                Text("Not listening").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .lineLimit(1)
        .truncationMode(.head)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

private struct DebugLogRowView: View {
    let row: DebugLogRow

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            switch row {
            case .attempt(let attempt):
                Image(systemName: attempt.status.symbol).foregroundStyle(attempt.status.color).accessibilityLabel(attempt.status.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text("“\(attempt.input)”").fontWeight(.medium)
                    Text(attempt.message).font(.callout).foregroundStyle(.secondary)
                }
            case .event(let event):
                Image(systemName: event.isError ? "exclamationmark.triangle.fill" : "info.circle")
                    .foregroundStyle(event.isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .accessibilityLabel(event.isError ? "Error" : "Event")
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                    if let message = event.message { Text(message).font(.callout).foregroundStyle(.secondary) }
                }
            }
            Spacer()
            Text(row.date, format: .dateTime.month().day().hour().minute().second())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .lineLimit(2)
        .padding(.vertical, 2)
    }
}

private struct DebugLogDetails: View {
    let row: DebugLogRow
    let log: DiagnosticLog

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch row {
            case .attempt(let attempt):
                AttemptDetails(attempt: attempt)
                if let problem = log.problem(with: attempt) {
                    Divider()
                    Text("What Happened Around It").font(.headline)
                    ForEach(problem.failures) { failure in
                        Label("“\(failure.input)”", systemImage: failure.status.symbol)
                            .fontWeight(failure.id == attempt.id ? .semibold : .regular)
                    }
                    if let next = problem.nextThatWorked, let seconds = problem.secondsUntilThen {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("“\(next.input)”", systemImage: next.status.symbol)
                            Text("The next command that worked, after \(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Nothing has worked since.").foregroundStyle(.secondary)
                    }
                }
            case .event(let event):
                Text(event.title).font(.headline)
                if let message = event.message { Text(message) }
                DetailList(details: event.details)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AttemptDetails: View {
    let attempt: Attempt

    var body: some View {
        Text("“\(attempt.input)”").font(.headline)
        Text(attempt.message)
        DetailList(details: attempt.details.merging(
            ["result": attempt.result, "time": attempt.seconds.map { "\(Int(($0 * 1000).rounded())) ms" }].compactMapValues(\.self)) { own, _ in own })
    }
}

private struct DetailList: View {
    let details: [String: String]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(details.sorted { $0.key < $1.key }, id: \.key) { name, value in
                GridRow {
                    Text(name).foregroundStyle(.secondary)
                    Text(value)
                }
            }
        }
        .font(.callout)
    }
}

extension Attempt.Status {
    fileprivate var symbol: String {
        switch self {
        case .worked: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .other: "circle.dashed"
        }
    }

    fileprivate var title: String {
        switch self {
        case .worked: "Worked"
        case .failed: "Problem"
        case .other: "Other"
        }
    }

    fileprivate var color: Color {
        switch self {
        case .worked: .green
        case .failed: .orange
        case .other: .secondary
        }
    }
}
