#if os(iOS)
// OuisprCore/Sources/OuisprCore/Design/OuisprHalo.swift
// The glass ring drawn around the mic pill and the ☰ while a voice note waits.
import SwiftUI

/// The glass ring drawn around the mic pill, as its own view so another control can
/// wear exactly the same aura (#639: the ☰ wears it while a voice note waits).
///
/// A capsule (or circle) of glass 10 pt wider and taller than the button it sits
/// behind — 66 × 46 around the 56 × 36 pill — with a coloured stroke on its edge.
/// It is a *background*: the caller draws its button on top, centred, and the ring
/// shows as a 5 pt rim around it.
public struct OuisprHalo: View {
    public let isPill: Bool
    public let color: Color
    public let opacity: Double
    public let lineWidth: CGFloat

    /// The ring's size for each shape: 66 × 46 for the pill, 92 for the circle.
    public static func size(isPill: Bool) -> CGSize {
        isPill ? CGSize(width: 66, height: 46) : CGSize(width: 92, height: 92)
    }

    public init(isPill: Bool, color: Color, opacity: Double, lineWidth: CGFloat) {
        self.isPill = isPill
        self.color = color
        self.opacity = opacity
        self.lineWidth = lineWidth
    }

    public var body: some View {
        let size = Self.size(isPill: isPill)
        let shape = isPill ? AnyShape(Capsule()) : AnyShape(Circle())
        shape
            .fill(Color.clear)
            .frame(width: size.width, height: size.height)
            .ouisprGlass(in: shape)
            .overlay(
                shape
                    .stroke(color.opacity(opacity), lineWidth: lineWidth)
                    .frame(width: size.width, height: size.height)
            )
    }
}
#endif
