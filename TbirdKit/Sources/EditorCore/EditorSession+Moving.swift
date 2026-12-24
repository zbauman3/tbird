import Foundation

/// Moving the cursor and finding text.
extension EditorSession {
    func move(_ direction: Direction, _ unit: TextUnit, extending: Bool) {
        // Like the arrow keys, which only end a selection.
        if unit == .character, !extending, !selection.isEmpty {
            let edge = direction == .backward ? selection.lowerBound : selection.upperBound
            return select(edge..<edge)
        }
        switch direction {
        case .backward:
            let target = navigator.neighbor(unit, direction, from: selection.lowerBound).lowerBound
            select(target..<(extending ? selection.upperBound : target))
        case .forward:
            let target = navigator.neighbor(unit, direction, from: selection.upperBound).upperBound
            select((extending ? selection.lowerBound : target)..<target)
        }
    }

    func moveToEdge(_ direction: Direction, _ unit: TextUnit, extending: Bool) {
        switch direction {
        case .backward:
            let target = navigator.unit(unit, at: selection.lowerBound).lowerBound
            select(target..<(extending ? selection.upperBound : target))
        case .forward:
            let target = navigator.unit(unit, at: selection.upperBound).upperBound
            select((extending ? min(selection.lowerBound, target) : target)..<target)
        }
    }

    func heading(_ direction: Direction) -> Int? {
        let positions = document.outline.map(\.position)
        return switch direction {
        case .backward: positions.last { $0 < selection.lowerBound }
        case .forward: positions.first { $0 > selection.lowerBound }
        }
    }

    func find(_ query: FindQuery, _ direction: Direction) {
        let matches = document.matches(for: query)
        let found = switch direction {
        case .forward: matches.first { $0.lowerBound >= selection.upperBound } ?? matches.first
        case .backward: matches.last { $0.upperBound <= selection.lowerBound } ?? matches.last
        }
        if let found { select(found) }
    }
}
