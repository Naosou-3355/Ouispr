// OuisprApp/Views/HomeModeTile.swift
// The mode tile (iOS 26): Home's mode button grows upward into a glass tile that holds
// the modes, the default mode, and the button itself at its foot.
import SwiftUI
import OuisprCore

// MARK: - Anchor

/// The mode button's frame, handed up to Home so the tile is drawn above the whole
/// screen, from the button's spot.
///
/// WHY Home draws the tile and not the button: grown in place, the tile would sit under
/// the rows that come after the button in Home's stack (« Récentes »), and a tap outside
/// it could not be caught over the rest of the screen.
struct HomeModeTileAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

// MARK: - Tile

/// The tile (lot 1.13, Alex, 29 Nov 2026, « Banc menu du mode vers le haut »: the tile,
/// « doux 0,38 s »): the button's own label stays at the foot, and the tile grows from it,
/// upward, over the character. The rows are the menu's (`HomeModeMenu`): each mode with
/// two or three words and the tick on the one that runs, then « Mode par défaut », which
/// turns the tile's content into the default's choices.
///
/// WHY the size is animated by hand and not by the glass morph (`glassEffectID`):
/// measured on the simulator, iOS 26.3, the morph swapped the capsule for the whole tile
/// from one frame to the next, with no stretch; a frame animated by hand stretched with
/// no frame over 16.7 ms.
///
/// Closes on a row, on the label at its foot, on a tap anywhere else, on VoiceOver's
/// escape (the two-finger scrub), and when Home goes away.
@available(iOS 26, *)
struct HomeModeTile: View {
    let picker: SmartModeHomePicker
    let mode: SmartMode?
    let defaultIdentifier: String?
    let onChoose: (SmartModeFanEntry) -> Void
    let onSetDefault: (SmartModeFanEntry) -> Void
    /// The closed button's frame, in this view's coordinate space.
    let buttonFrame: CGRect
    /// The space the tile may take: Home's size.
    let containerSize: CGSize
    @Binding var isPresented: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Grown to its full size. False on the first frame, so the tile starts as the button.
    @State private var expanded = false
    /// The default's choices instead of the modes.
    @State private var showsDefaults = false
    /// The rows' natural height, measured: what the tile grows to.
    @State private var contentHeight: CGFloat = 0
    /// The row VoiceOver lands on when the tile opens or changes page.
    @AccessibilityFocusState private var focusedRow: String?

    /// The label at the tile's foot, the button's height.
    private static let footHeight: CGFloat = 44
    private static let cornerRadius: CGFloat = 26
    /// The gap kept between the tile and the top of Home's content, which already sits
    /// 8 pt under the safe area.
    private static let topMargin: CGFloat = 0
    private static let backRowID = "tile.back"

    /// « Doux 0,38 s » (bench), SwiftUI's smooth spring: no overshoot. Reduce Motion
    /// fades the tile in place instead (Apple HIG, Motion).
    private var curve: Animation {
        reduceMotion ? .easeOut(duration: Motion.quick) : .smooth(duration: 0.38)
    }

    var body: some View {
        // Reduce Motion: the tile is at its full size from the start, and only fades.
        let grown = expanded || reduceMotion
        let width = grown ? tileWidth : buttonFrame.width
        let height = grown ? openHeight : buttonFrame.height
        let shape = RoundedRectangle(cornerRadius: grown ? Self.cornerRadius : buttonFrame.height / 2, style: .continuous)

        ZStack(alignment: .topLeading) {
            // A tap anywhere but the tile closes it. Past Home's margins too: the frame
            // is padded out over the system's side margins and the top bar's gap.
            Color.clear
                .contentShape(Rectangle())
                .padding(-64)
                .onTapGesture { close() }
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                ScrollView {
                    rows
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured in
                            let first = contentHeight == 0
                            if first {
                                contentHeight = measured
                                open()
                            } else {
                                withAnimation(curve) { contentHeight = measured }
                            }
                        }
                }
                // Scrolls only when the rows are taller than the room above the button
                // (a large text size on a small iPhone).
                .scrollDisabled(contentHeight + Self.footHeight <= availableHeight)
                .scrollBounceBehavior(.basedOnSize)
                .opacity(expanded ? 1 : 0)

                Button {
                    close()
                } label: {
                    HomeModeLabel(mode: mode, pointsUp: true)
                }
                .buttonStyle(GlassPressStyle(pressedScale: 1, pressedOpacity: 0.4))
                .frame(height: Self.footHeight)
                .accessibilityHint(Text("Closes the list"))
            }
            .frame(width: width, height: height, alignment: .bottom)
            // A tap on the tile's own gaps (reason text, divider, padding) must not fall
            // through to the catcher behind it and close it.
            .contentShape(shape)
            .onTapGesture {}
            .background {
                // The glass fades in as the tile grows: the closed button has none.
                shape.fill(.clear)
                    .glassEffect(.regular, in: shape)
                    .opacity(grown ? 1 : 0)
            }
            .clipShape(shape)
            .offset(x: tileX(width: width), y: buttonFrame.maxY - height)
            .opacity(reduceMotion && !expanded ? 0 : 1)
            // VoiceOver: the tile is a modal of its own, entered on its first row, left
            // by the escape gesture.
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { close() }
            .accessibilityIdentifier("home.modeTile")
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    // MARK: Size

    /// The tile's width: the native menu's, wider for the accessibility text sizes, never
    /// wider than Home's content area (which includes its side margins).
    private var tileWidth: CGFloat {
        let wanted: CGFloat = dynamicTypeSize.isAccessibilitySize ? 340 : 260
        return min(wanted, containerSize.width)
    }

    /// The tile's leading edge: centred on the button, kept inside the content area.
    private func tileX(width: CGFloat) -> CGFloat {
        min(max(buttonFrame.midX - width / 2, 0), max(containerSize.width - width, 0))
    }

    /// The room above the button's foot, down to it.
    private var availableHeight: CGFloat {
        max(buttonFrame.maxY - Self.topMargin, Self.footHeight)
    }

    private var openHeight: CGFloat {
        min(contentHeight + Self.footHeight, availableHeight)
    }

    // MARK: Rows

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsDefaults, let choices = HomeSmartModeCopy.defaultChoices(in: picker) {
                defaultRows(choices)
            } else {
                modeRows
            }
        }
        .padding(.top, 4)
        .frame(width: tileWidth, alignment: .leading)
    }

    @ViewBuilder
    private var modeRows: some View {
        // When modes cannot run, the reason comes first, ahead of the rows it greys out.
        if let reason = picker.unavailableReason {
            Text(verbatim: HomeSmartModeCopy.reasonText(reason))
                .font(.footnote)
                .foregroundStyle(Color.ouisprTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
        ForEach(picker.entries) { entry in
            let selected = picker.effectiveIdentifier == entry.id
            Button {
                onChoose(entry)
                close()
            } label: {
                HomeModeTileRow(
                    title: HomeSmartModeCopy.shortName(of: entry),
                    subtitle: HomeSmartModeCopy.subtitle(of: entry, in: picker),
                    leading: selected ? .tick : .none,
                    trailing: false
                )
            }
            .buttonStyle(HomeModeTileRowStyle())
            .disabled(!picker.canChoose(entry))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityFocused($focusedRow, equals: entry.id)
        }
        if let choices = HomeSmartModeCopy.defaultChoices(in: picker) {
            Divider().padding(.vertical, 4)
            Button {
                withAnimation(curve) { showsDefaults = true } completion: { focusedRow = Self.backRowID }
            } label: {
                HomeModeTileRow(
                    title: String(localized: "Default mode"),
                    subtitle: HomeSmartModeCopy.shortName(of: HomeSmartModeCopy.defaultEntry(defaultIdentifier, in: choices)),
                    leading: .pin,
                    trailing: true
                )
            }
            .buttonStyle(HomeModeTileRowStyle())
        }
    }

    @ViewBuilder
    private func defaultRows(_ choices: [SmartModeFanEntry]) -> some View {
        let current = HomeSmartModeCopy.defaultEntry(defaultIdentifier, in: choices)
        Button {
            withAnimation(curve) { showsDefaults = false } completion: { focusedRow = picker.entries.first?.id }
        } label: {
            HomeModeTileRow(title: String(localized: "Default mode"), subtitle: nil, leading: .back, trailing: false)
                .fontWeight(.semibold)
        }
        .buttonStyle(HomeModeTileRowStyle())
        .accessibilityLabel(Text("Back"))
        .accessibilityFocused($focusedRow, equals: Self.backRowID)
        Divider().padding(.vertical, 4)
        ForEach(choices) { entry in
            let selected = entry.id == current.id
            Button {
                onSetDefault(entry)
                close()
            } label: {
                HomeModeTileRow(title: HomeSmartModeCopy.shortName(of: entry), subtitle: nil,
                                leading: selected ? .tick : .none, trailing: false)
            }
            .buttonStyle(HomeModeTileRowStyle())
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    // MARK: Opening and closing

    private func open() {
        withAnimation(curve) {
            expanded = true
        } completion: {
            focusedRow = picker.entries.first?.id
        }
    }

    private func close() {
        // Not opened yet (no height measured): drop the tile at once rather than leave its
        // full-screen catcher over Home. Once it has opened, a second tap while it closes
        // is ignored.
        if contentHeight == 0 { isPresented = false; return }
        guard expanded else { return }
        withAnimation(curve) {
            expanded = false
        } completion: {
            isPresented = false
        }
    }
}

// MARK: - Row

/// One line of the tile: a leading mark (the tick, the pin, the way back), the name, the
/// two or three words under it, and a chevron for the row that opens the default's
/// choices. 48 pt tall, over Apple's 44 pt minimum (HIG, Accessibility): five rows and
/// the foot fit above the button on a 6.3" iPhone without scrolling.
private struct HomeModeTileRow: View {
    enum Leading { case none, tick, pin, back }

    let title: String
    let subtitle: String?
    let leading: Leading
    let trailing: Bool

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 10) {
            mark
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title)
                    .font(.body)
                    .foregroundStyle(Color.ouisprTextPrimary)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.footnote)
                        .foregroundStyle(Color.ouisprTextSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if trailing {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.ouisprTextTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1 : 0.4)
    }

    @ViewBuilder
    private var mark: some View {
        switch leading {
        case .none:
            Color.clear.frame(height: 1)
        case .tick:
            // The tick in the app's accent, as iOS draws it in its own menus.
            Image(systemName: "checkmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.ouisprAccentText)
        case .pin:
            Image(systemName: "pin")
                .font(.footnote)
                .foregroundStyle(Color.ouisprTextPrimary)
        case .back:
            Image(systemName: "chevron.left")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.ouisprTextPrimary)
        }
    }
}

/// A row under the finger takes a light veil, as a system menu row does.
private struct HomeModeTileRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.ouisprInk.opacity(configuration.isPressed ? 0.08 : 0))
    }
}
