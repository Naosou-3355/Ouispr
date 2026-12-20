#if os(iOS)
// OuisprCore/Sources/OuisprCore/Design/OuisprLogo.swift
// Static 3-bar logo drawn with the app icon's proportions.
import SwiftUI

/// Static 3-bar logo component matching the Ouispr app icon: flat ink bars.
///
/// WHY separate from BrandWaveform:
/// BrandWaveform is a multi-bar audio visualizer for recording feedback.
/// OuisprLogo is the actual logo: exactly 3 bars at brand proportions (18/42/27).
/// Used on HomeView, inside OuisprIconTile (paywall hero) and in the keyboard's
/// voice note chip and reader.
///
/// WHY every size derives from `height` (#636):
/// The bar width, the gap and the corner radius all come from `OuisprLogoGeometry`,
/// the app icon's ratios. A logo is a picture: it scales with the height its caller
/// gives it and keeps its shape at any size. Earlier versions used a fixed 4.5 pt
/// radius, a fixed 8 pt gap and a `@ScaledMetric` bar width that grew with Dynamic
/// Type, so the bars looked square-ended next to the icon and drifted further with
/// larger text sizes.
public struct OuisprLogo: View {
    /// Height of the tallest bar (center). The logo is as wide as it is tall.
    public var height: CGFloat = 80

    public init(height: CGFloat = 80) {
        self.height = height
    }

    public var body: some View {
        let barWidth = OuisprLogoGeometry.barWidth(forHeight: height)

        // WHY Capsule rather than RoundedRectangle(cornerRadius:):
        // a Capsule's corner radius is always half its shorter side, so the bar ends
        // are full semicircles at every size, exactly like the icon's rx = width / 2.
        //
        // WHY one flat ink color (`.primary`) for the three bars:
        // the app icon is flat, black bars on white in light mode and white on black
        // in dark mode. `.primary` is that ink: black in light mode, white in dark mode,
        // so the logo always matches the icon on the home screen.
        HStack(spacing: OuisprLogoGeometry.gap(forHeight: height)) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Color.primary)
                    .frame(width: barWidth, height: OuisprLogoGeometry.barHeightRatios[index] * height)
            }
        }
        .frame(height: height)
    }
}
#endif
