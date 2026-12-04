#if os(iOS)
// OuisprCore/Sources/OuisprCore/Design/InkMenuBars.swift
// The keyboard bar's menu glyph: three horizontal ink bars, drawn like the mic's.
import SwiftUI

/// Three thin horizontal bars with capsule ends, in the ink of `InkMicBars`
/// (lot 1.13, Alex: the grey ☰ pill « incohérent avec le design »), and no backing,
/// like the mic. Lighter than the mic's bars since 1.1: the menu is secondary.
///
/// WHY HORIZONTAL AND EVEN: the mic's bars stand upright at three heights, the logo. Lying
/// down at one length they read as a menu, so the two ends of the bar stay apart at a
/// glance.
public struct InkMenuBars: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        // On `InkMicBars`' 24-unit grid, but finer than the mic since 1.1 (retour 3 d'Alex,
        // 30 nov. 2026: « vraiment très imposants », to make « plus épurés, minimalistes »):
        // bars 3 units thick (was 5), 7 apart (was 9), 18 long (was 20).
        let unit = min(rect.width, rect.height) / 24
        let thickness = 3 * unit
        let length = 18 * unit
        var path = Path()
        for offset in [-7.0, 0, 7.0] {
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
