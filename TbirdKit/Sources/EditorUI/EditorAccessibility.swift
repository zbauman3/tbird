import AppKit
import EditorCore

/// Tells VoiceOver about what is drawn but not typed: list markers, checkboxes, and headings.
extension EditorTextView {
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        guard let text = super.accessibilityAttributedString(for: range) else { return nil }
        let result = NSMutableAttributedString(attributedString: text)
        let paragraphs = session.document.paragraphs
        for (item, marker) in zip(paragraphs, RichDocument.listMarkers(for: paragraphs)) {
            guard let marker, item.start < NSMaxRange(range), item.end > range.location else { continue }
            let start = max(item.start - range.location, 0)
            let part = NSRange(location: start, length: min(item.end - range.location, result.length) - start)
            guard part.length > 0 else { continue }
            result.addAttributes([
                .accessibilityListItemPrefix: NSAttributedString(string: marker.spokenText),
                .accessibilityListItemLevel: item.paragraph.format.indent,
            ], range: part)
        }
        return result
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        var actions = super.accessibilityCustomActions() ?? []
        if session.canPerform(.toggleChecked) {
            let isChecked = session.isActive(.toggleChecked)
            actions.append(NSAccessibilityCustomAction(name: isChecked ? "Mark as not checked" : "Mark as checked") { [session] in
                session.perform(.toggleChecked)
            })
        }
        return actions
    }

    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        super.accessibilityCustomRotors() + [NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: self)]
    }
}

extension EditorTextView: @MainActor NSAccessibilityCustomRotorItemSearchDelegate {
    /// Finds the next or previous heading for VoiceOver's Headings rotor.
    func rotor(
        _ rotor: NSAccessibilityCustomRotor, resultFor parameters: NSAccessibilityCustomRotor.SearchParameters
    ) -> NSAccessibilityCustomRotor.ItemResult? {
        let filter = parameters.filterString
        let headings = session.document.outline.filter { filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter) }
        let current = parameters.currentItem?.targetRange.location
        let isForward = parameters.searchDirection == .next
        let found = isForward
            ? headings.first { heading in current.map { heading.position > $0 } ?? true }
            : headings.last { heading in current.map { heading.position < $0 } ?? true }
        guard let found else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: self)
        let item = session.document.paragraphs(touching: found.position..<found.position)[0]
        result.targetRange = NSRange(item.range)
        result.customLabel = found.title
        return result
    }
}

private extension ListMarker {
    var spokenText: String {
        switch self {
        case .checkbox(let isChecked): isChecked ? "checked" : "not checked"
        case .bullet: "bullet"
        case .number: text
        }
    }
}
