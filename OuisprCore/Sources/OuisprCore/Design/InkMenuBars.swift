#if os(iOS)
// OuisprCore/Sources/OuisprCore/Design/InkMenuBars.swift
// The keyboard bar's menu glyph: three horizontal ink bars, drawn like the mic's.
import SwiftUI

/// Three horizontal bars with capsule ends, at the stroke and spacing of `InkMicBars`
/// (lot 1.13, Alex: the grey ☰ pill « incohérent avec le design »). Same ink, same weight
/// as the mic opposite it, and no backing, like the mic.
///
/// WHY HORIZONTAL AND EVEN: the mic's bars stand upright at three heights, the logo. Lying
/// down at one length they read as a menu, so the two ends of the bar stay apart at a
/// glance.
public struct InkMenuBars: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        // On `InkMicBars`' 24-unit grid: bars 5 units thick, 9 units apart, 20 long.
        let unit = min(rect.width, rect.height) / 24
        let thickness = 5 * unit
        let length = 20 * unit
        var path = Path()
        for offset in [-9.0, 0, 9.0] {
            let y = rect.midY + offset * unit
            path.addRoundedRect(
                in: CGRect(x: rect.midX - length / 2, y: y - thickness / 2, width: length, height: thickness),
                cornerSize: CGSize(width: thickness / 2, height: thickness / 2)
            )
        }
        return path
    }
}
#endif
