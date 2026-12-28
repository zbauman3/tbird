import SwiftUI

/// How big the controls of a bar are. Everything in this module follows it, so set it once for a whole bar:
/// `.environment(\.barScale, BarScale(height: 32))`.
///
/// Controls made elsewhere can join in by asking it for each length: `scale(14)` is 14 points at the regular size.
public struct BarScale: Equatable, Sendable {
    /// The height of a control that all other lengths are given for.
    public static let regularHeight: CGFloat = 24

    /// The height of each control.
    public let height: CGFloat

    public init(height: CGFloat = regularHeight) { self.height = height }

    /// Whole points, so that edges stay sharp.
    public func callAsFunction(_ length: CGFloat) -> CGFloat { (length * height / Self.regularHeight).rounded() }
}

extension EnvironmentValues {
    @Entry public var barScale = BarScale()
}
