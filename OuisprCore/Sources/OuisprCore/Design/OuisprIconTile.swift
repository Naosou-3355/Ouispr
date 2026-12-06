#if os(iOS)
// OuisprCore/Sources/OuisprCore/Design/OuisprIconTile.swift
// The app icon drawn in SwiftUI: the logo on its squircle tile.
import SwiftUI

/// The Ouispr app icon, drawn in SwiftUI: `OuisprLogo` centered on the icon's
/// tile, white in light mode and black in dark mode, like the home screen icon.
///
/// WHY a view and not the AppIcon image:
/// iOS does not expose an app's own icon as an image a view can load, and a copy
/// in an asset catalog would be a second source of truth to keep in sync. This view
/// reads the same ratios as the logo (`OuisprLogoGeometry`), so it follows any change.
///
/// WHY the tile is sized from the logo:
/// The paywall used to wrap the logo in `.padding(20)`, which made the tile wider
/// than tall (about 92 × 88 pt) because the padding ignored the icon's proportions.
/// Here the side is `logoHeight × 80 / 42`, so the tile is square and the bars fill
/// it exactly as they fill the icon (#636).
///
/// Effects that belong to one screen (the paywall's glow) stay with the caller.
public struct OuisprIconTile: View {
    /// Height of the logo's tallest bar. The tile's side derives from it.
    public var logoHeight: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(logoHeight: CGFloat) {
        self.logoHeight = logoHeight
    }

    public var body: some View {
        let side = OuisprLogoGeometry.tileSide(forHeight: logoHeight)
        // WHY style: .continuous:
        // iOS masks app icons with a "squircle", whose curve eases into the straight
        // edge instead of meeting it at a sharp point like a plain circular corner.
        // `.continuous` draws that same curve, so the tile reads as the icon.
        let tileShape = RoundedRectangle(
            cornerRadius: OuisprLogoGeometry.tileCornerRadius(forSide: side),
            style: .continuous
        )

        // The tile follows the app icon: white with black bars in light mode, black
        // with white bars in dark mode. OuisprLogo draws in `.primary`, which already
        // inverts with the color scheme, so only the tile's fill is chosen here.
        OuisprLogo(height: logoHeight)
            .frame(width: side, height: side)
            .background(tileShape.fill(colorScheme == .dark ? Color.black : Color.white))
            .overlay(
                // A hairline edge so the white tile stays visible on a light background,
                // and the black one on a dark background. strokeBorder draws inside the
                // shape, so the tile keeps its size.
                tileShape.strokeBorder(
                    Color.primary.opacity(0.12),
                    lineWidth: OuisprLogoGeometry.tileStrokeWidth(forSide: side)
                )
            )
    }
}
#endif
