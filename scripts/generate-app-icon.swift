#!/usr/bin/env swift
// scripts/generate-app-icon.swift
// Generates the Ouispr app icon PNGs (1024x1024): the logo's three bars, flat.
// Usage: swift scripts/generate-app-icon.swift
//
// Source of truth: assets/brand/appicon-{light,dark,tinted}.svg (80x80 viewBox).
// - Light appearance: black bars on white  -> AppIcon-1024.png
// - Dark appearance:  white bars on black  -> AppIcon-1024-dark.png
// - Tinted:           white bars on black  -> AppIcon-1024-tinted.png (iOS applies the tint)
// No alpha channel: App Store icons must be opaque.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let scale = CGFloat(size) / 80

/// The three bars in SVG units: x, height. Width 9, capsule ends, centered at y = 40.
let bars: [(x: CGFloat, height: CGFloat)] = [(19, 18), (35.5, 42), (52, 27)]
let barWidth: CGFloat = 9

func render(background: CGFloat, bars barGray: CGFloat, to path: String) {
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        fatalError("Cannot create the bitmap context")
    }
    ctx.setFillColor(CGColor(colorSpace: space, components: [background, background, background, 1])
                     ?? CGColor(gray: background, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    ctx.setFillColor(CGColor(colorSpace: space, components: [barGray, barGray, barGray, 1])
                     ?? CGColor(gray: barGray, alpha: 1))
    for bar in bars {
        // Bars are vertically centered, so the flipped CG origin does not matter.
        let rect = CGRect(x: bar.x * scale, y: (40 - bar.height / 2) * scale,
                          width: barWidth * scale, height: bar.height * scale)
        let radius = barWidth * scale / 2
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
    }
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                                                     UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot write \(path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("Cannot write \(path)") }
    print("Wrote \(path)")
}

let projectDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
let assetDir = projectDir + "/OuisprApp/Assets.xcassets/AppIcon.appiconset"

render(background: 1, bars: 0, to: assetDir + "/AppIcon-1024.png")
render(background: 0, bars: 1, to: assetDir + "/AppIcon-1024-dark.png")
render(background: 0, bars: 1, to: assetDir + "/AppIcon-1024-tinted.png")
