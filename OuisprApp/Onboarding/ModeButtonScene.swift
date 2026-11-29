// OuisprApp/Onboarding/ModeButtonScene.swift
// What's new: Home's mode button and its tile, drawn and looping (audit of 26 Nov 2026).
import SwiftUI
import OuisprCore

/// What's new's first page since the mode button replaced the long press on Home's mic:
/// the mode's name under the character is the button, and a tap on it chooses the mode of
/// the next dictation (« Banc Ouispr épuré », 27 Nov 2026). The default is set in the same
/// menu, which since lot 1.13 is a tile the button stretches up into. The keyboard's long-press fan is unchanged, so the onboarding keeps its
/// own Smart Modes scene; only What's new, which announced the removed dial, changes.
struct ModeButtonScenePage: View {
    var eyebrow: Text?
    @ObservedObject var modelManager: ModelManager
    let modelIdentifier: String
    let onNext: () -> Void

    var body: some View {
        OnboardingScenePage(
            eyebrow: eyebrow,
            title: Text("Choose the mode before you speak",
                        comment: "What's new, first page: title about Home's mode button, top left (audit of 26 Nov 2026)."),
            line: Text("Tap the mode's name under the character: you choose the mode of the next dictation. Your default mode is in the same menu.",
                       comment: "What's new, first page: the line under the title. The mode's name under Home's character opens a menu: the next dictation's mode, and a submenu for the default."),
            modelManager: modelManager,
            modelIdentifier: modelIdentifier,
            onNext: onNext
        ) {
            FeatureSceneCard(phoneEnd: .top, loopSeconds: ModeButtonScript.loop,
                             stillSeconds: ModeButtonScript.still) { time in
                ModeButtonScene(time: time)
            }
        }
    }
}

/// The scene's clock, in seconds of its 5 s loop.
enum ModeButtonScript {
    static let loop = 5.0
    /// Under Reduce Motion: the tile open, Normal ticked, the finger on Liste.
    static let still = 2.2
    static let firstTap = 1.0
    static let chooseList = 2.6
}

/// One frame of the scene: the mode's name under Home's character, the tile it stretches
/// up into (lot 1.13), and a finger.
private struct ModeButtonScene: View {
    let time: Double
    private typealias Script = ModeButtonScript

    /// Home's tile since lot 1.13: the name and two or three words, no glyph.
    private static var rows: [(name: LocalizedStringKey, detail: Text)] {
        [
            ("Normal", Text("Cleaned up, nothing more")),
            ("List", Text("Key points")),
            // The words Home's tile shows under « Traduire → EN »: « En anglais ».
            ("Translate", Text(verbatim: HomeSmartModeCopy.translationSummary(of: "translate.en")))
        ]
    }

    /// The width the mock-ups are drawn at, as in the other scenes, and the part of the
    /// screen the card shows: the mode's line and the tile above it.
    private static let screenWidth = SmartModesSceneMetrics.screenWidth
    private static let screenHeight: CGFloat = 310
    /// The label's centre, low in the card: the tile grows up from it.
    private static let labelY: CGFloat = 270
    private static let labelWidth: CGFloat = 96
    private static let footHeight: CGFloat = 44
    private static let tileWidth: CGFloat = 230
    private static let rowHeight: CGFloat = 48
    private static let rowsTop: CGFloat = 4

    /// The rows, the divider and the default's row above the label at the foot.
    private static var tileHeight: CGFloat {
        rowsTop + rowHeight * CGFloat(rows.count) + 9 + 44 + footHeight
    }

    var body: some View {
        GeometryReader { geometry in
            screen
                .frame(width: Self.screenWidth, height: Self.screenHeight, alignment: .topLeading)
                .clipped()
                .scaleEffect(geometry.size.width / Self.screenWidth, anchor: .topLeading)
        }
        .aspectRatio(Self.screenWidth / Self.screenHeight, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var screen: some View {
        let label = CGPoint(x: Self.screenWidth / 2, y: Self.labelY)
        let open = tileOpen
        let width = Self.labelWidth + (Self.tileWidth - Self.labelWidth) * open
        let height = Self.footHeight + (Self.tileHeight - Self.footHeight) * open
        let bottom = Self.labelY + Self.footHeight / 2
        return ZStack(alignment: .topLeading) {
            Color.ouisprBackground
            tile(open: open)
                .frame(width: width, height: height, alignment: .bottom)
                .background(RoundedRectangle(cornerRadius: 22 + 4 * open, style: .continuous)
                    .fill(Color.ouisprSurface)
                    .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
                    .opacity(open))
                .clipShape(RoundedRectangle(cornerRadius: 22 + 4 * open, style: .continuous))
                .position(x: label.x, y: bottom - height / 2)
            finger
                .position(fingerPosition(label: label))
                .opacity(fingerOpacity)
        }
    }

    // MARK: Pieces

    /// The tile: the rows, faded in as it grows, above the label, which stays at its
    /// spot at the foot.
    private func tile(open: Double) -> some View {
        VStack(spacing: 0) {
            rowsBlock
                .opacity(open)
            modeLabel
                .frame(height: Self.footHeight)
        }
    }

    /// « Normal ⌄ » as `HomeModeLabel` draws it since lot 1.13: the name in bold ink at
    /// 50 %, a thin chevron, turned up while the tile is open.
    private var modeLabel: some View {
        HStack(spacing: 5) {
            Text(listChosen ? "List" : "Normal")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.ouisprInk.opacity(0.5))
            Image(systemName: tileOpen > 0.5 ? "chevron.up" : "chevron.down")
                .font(.caption2.weight(.regular))
                .imageScale(.small)
                .foregroundStyle(Color.ouisprTextTertiary)
        }
        .padding(.horizontal, 10)
    }

    /// The tile's rows: no title, the name and two or three words per mode, the tick on
    /// the mode that runs, then the default mode.
    private var rowsBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 10) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.ouisprAccentText)
                        .frame(width: 18)
                        .opacity(index == 0 ? 1 : 0)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.name)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.ouisprTextPrimary)
                        row.detail
                            .font(.system(size: 12))
                            .foregroundStyle(Color.ouisprTextSecondary)
                    }
                    Spacer(minLength: 6)
                }
                .padding(.horizontal, 14)
                .frame(height: Self.rowHeight)
            }
            Divider().padding(.vertical, 4)
            HStack(spacing: 10) {
                Image(systemName: "pin")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.ouisprTextPrimary)
                    .frame(width: 18)
                Text("Default mode")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.ouisprTextPrimary)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ouisprTextTertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
        }
        .padding(.top, Self.rowsTop)
        .frame(width: Self.tileWidth, alignment: .leading)
        .fixedSize()
    }

    /// A fingertip.
    private var finger: some View {
        Circle().fill(Color.ouisprTextPrimary.opacity(0.18)).frame(width: 34, height: 34)
            .scaleEffect(isTapping ? 0.85 : 1)
    }

    // MARK: Timing

    private func ramp(_ from: Double, _ duration: Double) -> Double {
        let k = min(1, max(0, (time - from) / duration))
        return k * k * (3 - 2 * k)
    }

    /// 0 closed, 1 open: grown after the tap on the name, folded after the choice. 0.38 s,
    /// the tile's « doux » on Home.
    private var tileOpen: Double {
        if time < Script.chooseList + 0.2 { return ramp(Script.firstTap, 0.38) }
        return 1 - ramp(Script.chooseList + 0.2, 0.38)
    }

    private var listChosen: Bool { time >= Script.chooseList + 0.2 }

    private var isTapping: Bool {
        [Script.firstTap, Script.chooseList].contains { abs(time - $0) < 0.12 }
    }

    private var fingerOpacity: Double {
        if time < 0.5 { return ramp(0.3, 0.2) }
        if time > Script.chooseList + 0.5 { return 1 - ramp(Script.chooseList + 0.5, 0.3) }
        return 1
    }

    /// On the name, then on the List row, above it in the tile.
    private func fingerPosition(label: CGPoint) -> CGPoint {
        let tileTop = Self.labelY + Self.footHeight / 2 - Self.tileHeight
        let list = CGPoint(x: label.x - 40, y: tileTop + Self.rowsTop + Self.rowHeight * 1.5)
        func lerp(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
        }
        let start = CGPoint(x: label.x + 60, y: label.y - 80)
        if time < Script.firstTap { return lerp(start, label, ramp(0.4, 0.5)) }
        return lerp(label, list, ramp(Script.firstTap + 0.5, 0.6))
    }
}
