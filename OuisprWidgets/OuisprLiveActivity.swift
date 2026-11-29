// OuisprWidgets/OuisprLiveActivity.swift
// Live Activity views for Dynamic Island + Lock Screen banner.
import ActivityKit
import SwiftUI
import WidgetKit
import OuisprCore

/// Live Activity configuration for Ouispr.
///
/// Since lot 1.12 (owner's bench of 29 Nov 2026) the dictation is drawn by the app's
/// ink character rather than by the logo bars and SF Symbols: eyes at rest, the wave
/// while it listens, a crest while it works, laughing eyes when the text is written.
/// The character, its words and its buttons live in `LiveActivityInk.swift`.
struct OuisprLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OuisprLiveActivityAttributes.self) { context in
            // Lock Screen / StandBy banner
            lockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded view (long press on Dynamic Island)
                DynamicIslandExpandedRegion(.leading) {
                    expandedLeading(context: context)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    expandedTrailing(context: context)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    expandedBottom(context: context)
                }
            } compactLeading: {
                compactLeading(context: context)
            } compactTrailing: {
                compactTrailing(context: context)
            } minimal: {
                // Minimal view when multiple Live Activities compete for space
                minimalView(context: context)
            }
            .widgetURL(tapURL(context: context))
        }
    }

    // MARK: - Sizes

    /// The character's scale per presentation, in points per point of the app's 240 pt
    /// character: the wave is about 40 pt wide in the pill, 58 pt expanded.
    private enum InkScale {
        static let compact: CGFloat = 0.34
        static let minimal: CGFloat = 0.3
        static let expanded: CGFloat = 0.5
    }

    // MARK: - Voice notes (#620)

    /// The voice note ring, when it owns the island for this state. Nil means the
    /// dictation draws, exactly as it did before #620: every region below asks this
    /// first and otherwise falls through to its original switch, untouched. The rule
    /// is `LiveActivityRenderOwner`, tested in OuisprCore per state combination.
    private func voiceNotes(_ context: ActivityViewContext<OuisprLiveActivityAttributes>) -> VoiceNoteActivityContent? {
        let phase = LiveActivityStateMachine.Phase(rawValue: context.state.phase.rawValue) ?? .idle
        guard LiveActivityRenderOwner.resolve(phase: phase, voiceNote: context.state.voiceNote) == .voiceNotes else {
            return nil
        }
        return context.state.voiceNote
    }

    /// Where a tap goes: the voice note screen when the ring owns the island, the app
    /// as before otherwise.
    private func tapURL(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> URL? {
        voiceNotes(context)?.url ?? URL(string: "ouispr://open")
    }

    // MARK: - Compact Views (Dynamic Island pill)

    /// Compact leading: the character in its pose; while recording, the wave follows
    /// the voice the app pushes once a second.
    @ViewBuilder
    private func compactLeading(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if voiceNotes(context) != nil {
            // The Ouispr logo, whatever the notes are doing (#620 decision 11).
            MiniLogoBars(levels: [0.43, 1.0, 0.64], animated: false)
                .frame(width: 20, height: 14)
        } else {
            LiveInkCharacter(pose: LiveInkPose.of(context.state), scale: InkScale.compact, ink: LiveInk.island)
                .frame(height: 24)
                .accessibilityElement()
                .accessibilityLabel(LiveInkWords.state(context.state))
        }
    }

    /// Compact trailing: the elapsed time while recording, in ink. The other phases
    /// leave it empty, the character says it; a failure says « Échec », in red, the one
    /// genuine error the island shows.
    @ViewBuilder
    private func compactTrailing(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if let note = voiceNotes(context) {
            VoiceNoteCompactTrailing(note: note)
        } else {
            switch context.state.phase {
            case .recording:
                if let startDate = context.state.recordingStartDate {
                    // About the width of the wave across the island, so the pill stays
                    // balanced around the camera.
                    LiveInkTimer(start: startDate, ink: LiveInk.island, size: 15, width: 40)
                }
            case .failed:
                Text("Failed")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.ouisprRecording)
            case .standby, .transcribing, .processing, .ready:
                EmptyView()
            }
        }
    }

    // MARK: - Minimal View

    /// Minimal: the character's eyes in their pose, never following the voice (owner's
    /// choice): eyes at rest and while recording, the crest while it works, laughing
    /// eyes when it is done.
    @ViewBuilder
    private func minimalView(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if let note = voiceNotes(context) {
            // Smaller than the compact ring: the minimal circle is tighter still.
            VoiceNoteRing(note: note, diameter: 14, lineWidth: 2, countSize: 7, ink: LiveInk.island)
        } else {
            LiveInkCharacter(
                pose: LiveInkPose.of(context.state, followsVoice: false),
                scale: InkScale.minimal,
                ink: LiveInk.island,
                boxWidth: 24
            )
            .frame(height: 20)
            .accessibilityElement()
            .accessibilityLabel(LiveInkWords.state(context.state))
        }
    }

    // MARK: - Expanded Views (long press)

    @ViewBuilder
    private func expandedLeading(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if voiceNotes(context) != nil {
            // Logo on the left, on the alert and on a long-press alike (decision 10).
            HStack(spacing: 8) {
                MiniLogoBars(levels: [0.43, 1.0, 0.64], animated: false)
                    .frame(width: 24, height: 18)
                Text(verbatim: "Ouispr")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(LiveInk.island)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        } else {
            HStack(spacing: 8) {
                LiveInkCharacter(pose: LiveInkPose.of(context.state), scale: InkScale.expanded, ink: LiveInk.island)
                    .frame(height: 40)
                // One line, whatever the language (#664): a word that does not fit
                // shrinks a little, then truncates, rather than wrapping.
                LiveInkWords.state(context.state)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(LiveInk.island.opacity(context.state.phase == .failed ? 0.7 : 1))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .accessibilityElement(children: .combine)
            // Beside the camera the leading region is about 120 pt wide, and the word
            // truncated to « J'éc… » even with the region given priority (simulator,
            // lot 1.12). Below the camera it has the island's width.
            .dynamicIsland(verticalPlacement: .belowIfTooWide)
        }
    }

    @ViewBuilder
    private func expandedTrailing(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if let note = voiceNotes(context), note.isAlerting {
            // The alert's layout (#620 decision 10): the ring, large, on the right.
            VoiceNoteRing(note: note, diameter: 44, lineWidth: 5, countSize: 18, ink: LiveInk.island)
                .frame(maxHeight: .infinity, alignment: .center)
        } else {
            HStack(spacing: 10) {
                Spacer(minLength: 0) // Push trailing elements to the right edge
                switch context.state.phase {
                case .standby:
                    // Power: ends the Live Activity through its intent, without opening
                    // the app. Mic: the dictate deep link, as before.
                    LiveInkPowerButton(ink: LiveInk.island, diameter: 34)
                    LiveInkMicButton(ink: LiveInk.island, onInk: LiveInk.onInk(.dark), diameter: 34)
                case .recording:
                    if let startDate = context.state.recordingStartDate {
                        LiveInkTimer(start: startDate, ink: LiveInk.island, size: 16, width: 48)
                    }
                    LiveInkStopButton(ink: LiveInk.island, onInk: LiveInk.onInk(.dark), diameter: 34)
                case .transcribing, .processing, .ready, .failed:
                    EmptyView()
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
            // On the same row as the leading region, once it has moved below the camera.
            .dynamicIsland(verticalPlacement: .belowIfTooWide)
        }
    }

    @ViewBuilder
    private func expandedBottom(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if let note = voiceNotes(context) {
            // Under the dictation buttons on a long-press (decision 13), alone under the
            // logo and the large ring on the alert (decision 10).
            VoiceNoteLine(note: note, showsRing: !note.isAlerting, fontSize: note.isAlerting ? 15 : 13, ink: LiveInk.island)
                .padding(.horizontal, 8)
        } else if context.state.phase == .ready, let preview = context.state.transcriptionPreview {
            // The user's own words, shown verbatim.
            Text(verbatim: preview)
                .font(.system(size: 13))
                .foregroundColor(LiveInk.island.opacity(0.8))
                .lineLimit(2)
                .padding(.horizontal, 8)
        }
    }

    // MARK: - Lock Screen Banner

    @ViewBuilder
    private func lockScreenView(context: ActivityViewContext<OuisprLiveActivityAttributes>) -> some View {
        if let note = voiceNotes(context) {
            // iPhones without a Dynamic Island get the same design here (decision 12).
            VoiceNoteLockScreen(note: note)
                .widgetURL(tapURL(context: context))
        } else {
            DictationLockScreen(state: context.state)
        }
    }
}

// MARK: - Lock Screen (dictation)

/// The Lock Screen banner (and the banner of an iPhone without a Dynamic Island): the
/// expanded island's layout on the system's own background, its ink following the
/// system's light or dark appearance (owner's choice, 29 Nov 2026).
private struct DictationLockScreen: View {
    let state: OuisprLiveActivityAttributes.ContentState

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ink = LiveInk.ink(colorScheme)
        HStack(spacing: 12) {
            LiveInkCharacter(pose: LiveInkPose.of(state), scale: 0.5, ink: ink)
                .frame(height: 40)

            VStack(alignment: .leading, spacing: 2) {
                LiveInkWords.state(state)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(ink.opacity(state.phase == .failed ? 0.7 : 1))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if state.phase == .ready, let preview = state.transcriptionPreview {
                    // The user's own words, shown verbatim.
                    Text(verbatim: preview)
                        .font(.system(size: 13))
                        .foregroundColor(ink.opacity(0.7))
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)

            switch state.phase {
            case .standby:
                HStack(spacing: 8) {
                    LiveInkPowerButton(ink: ink, diameter: 36)
                    LiveInkMicButton(ink: ink, onInk: LiveInk.onInk(colorScheme), diameter: 36)
                }
            case .recording:
                HStack(spacing: 10) {
                    if let startDate = state.recordingStartDate {
                        LiveInkTimer(start: startDate, ink: ink, size: 16, width: 48)
                    }
                    LiveInkStopButton(ink: ink, onInk: LiveInk.onInk(colorScheme), diameter: 36)
                }
            case .transcribing, .processing, .ready, .failed:
                EmptyView()
            }
        }
        .padding(14)
        // The system's own Lock Screen background (no tint), and its dismiss control in
        // the same ink as the rest.
        .activityBackgroundTint(nil)
        .activitySystemActionForegroundColor(ink)
    }
}

// MARK: - Voice note ring (#620)

/// Colours of the ring, from the brand kit. A pending segment is the surface's ink,
/// faint: light on the island, dark on a light Lock Screen (lot 1.12).
private enum RingColor {
    static let ready = Color.ouisprSuccess
    static let failed = Color.ouisprRecording

    static func of(_ segment: VoiceNoteSegment, ink: Color) -> Color {
        switch segment {
        case .pending: return ink.opacity(0.35)
        case .ready: return ready
        case .failed: return failed
        }
    }
}

/// The ring (#620 decision 9): one segment per note in share order, the number of
/// ready unread notes in the centre, white, like a badge.
///
/// Motion (decision 14), all under 2 s and none when the screen is dimmed
/// (`isLuminanceReduced`, the Always-On case): a segment that changes colour sweeps
/// into its new colour, the number rolls with `numericText`, and the ring settles
/// from a slightly smaller size when every note is finished. Live Activities run no
/// timeline of their own — each animation is the transition between two pushed
/// states — so the "pulse" is that one settling step, not a loop.
private struct VoiceNoteRing: View {
    let note: VoiceNoteActivityContent
    let diameter: CGFloat
    let lineWidth: CGFloat
    let countSize: CGFloat
    /// The surface's ink, for the pending segments and the count.
    let ink: Color

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let count = note.segments.count
        // A small gap between segments so two of the same colour read as two notes.
        let gap = count > 1 ? 0.035 : 0
        ZStack {
            ForEach(Array(note.segments.enumerated()), id: \.offset) { index, segment in
                Circle()
                    .trim(from: Double(index) / Double(count) + gap / 2,
                          to: Double(index + 1) / Double(count) - gap / 2)
                    .stroke(RingColor.of(segment, ink: ink), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if note.readyCount > 0 {
                Text(verbatim: "\(note.readyCount)")
                    .font(.system(size: countSize, weight: .bold, design: .rounded))
                    .foregroundColor(ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(note.allFinished || isLuminanceReduced ? 1 : 0.92)
        .animation(isLuminanceReduced ? nil : .easeOut(duration: 0.6), value: note.segments)
        .animation(isLuminanceReduced ? nil : .spring(duration: 0.8, bounce: 0.4), value: note.allFinished)
        .animation(isLuminanceReduced ? nil : .default, value: note.readyCount)
        // The words come localised from OuisprApp, which builds them with its own catalog
        // (`VoiceNoteCopy`), so they are printed verbatim here. The brand is the fallback
        // for the first seconds of a note, when there is no line yet; it is the same in
        // every language, so it is spoken verbatim.
        .accessibilityLabel(note.statusLine.map { Text(verbatim: $0) } ?? note.receivedLine.map { Text(verbatim: $0) } ?? Text(verbatim: "Ouispr"))
    }
}

/// Compact trailing: the "received" glyph entering from the top while a slow note
/// runs (decision 6), the ring otherwise.
///
/// No text here (device test, 2026-10-01): iOS fixes the compact island's height and
/// grows its width with the content, so "Message vocal reçu" stretched the pill into
/// a long thin bar. The words stay in the expanded view; the compact one keeps its
/// normal size.
///
/// The ring is 17 pt and sits flush right behind invisible leading space. At 20 pt its
/// right side was cut by the island's rounded edge; with a 4 pt trailing inset instead,
/// its left side was cut, because the padding pushed it past the leading bound of the
/// trailing region (both on an iPhone 15 Pro Max, 2026-10-01). Widening the region on
/// its leading side is what leaves the ring whole.
private struct VoiceNoteCompactTrailing: View {
    let note: VoiceNoteActivityContent

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        ZStack {
            if note.receivedLine != nil {
                VoiceNoteReceivedGlyph(diameter: 17, label: note.receivedLine)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                VoiceNoteRing(note: note, diameter: 17, lineWidth: 2.2, countSize: 9, ink: LiveInk.island)
                    .transition(.opacity)
            }
        }
        .padding(.leading, 6)
        .animation(isLuminanceReduced ? nil : .easeOut(duration: 0.5), value: note.receivedLine)
    }
}

/// "A voice note came in": a pending ring, the shape the note is about to take,
/// with a down arrow in its centre. Chosen over a bare SF Symbol (`arrow.down.circle`
/// reads as "download", `waveform` alone as "recording") because it is the ring's own
/// first frame: the arrow gives way to the count when the note is ready, in place.
private struct VoiceNoteReceivedGlyph: View {
    let diameter: CGFloat
    /// "Voice note received", localised by OuisprApp.
    let label: String?

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.35), lineWidth: 2.2)
            Image(systemName: "arrow.down")
                .font(.system(size: diameter * 0.5, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityLabel(label.map { Text(verbatim: $0) } ?? Text(verbatim: "Ouispr"))
    }
}

/// The voice notes line: "N voice notes ready · Tap to read" (decision 10), with a
/// small ring in front of it on a long-press, where the dictation buttons hold the
/// top of the expanded island (decision 13).
private struct VoiceNoteLine: View {
    let note: VoiceNoteActivityContent
    let showsRing: Bool
    let fontSize: CGFloat
    let ink: Color

    var body: some View {
        // Centred in the expanded bottom region (device test, 2026-10-01): left-aligned
        // under the logo and the buttons, it read as belonging to neither.
        HStack(spacing: 8) {
            if showsRing {
                VoiceNoteRing(note: note, diameter: 18, lineWidth: 2.5, countSize: 9, ink: ink)
            }
            // Localised by OuisprApp (`VoiceNoteCopy`), printed as is.
            if let line = note.statusLine ?? note.receivedLine {
                Text(verbatim: line)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundColor(ink.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// The Lock Screen and the banner of an iPhone without a Dynamic Island: the same
/// design, logo, line, ring (decision 12). Since lot 1.12 on the system's own
/// background, in the ink of its light or dark appearance, like the dictation banner.
private struct VoiceNoteLockScreen: View {
    let note: VoiceNoteActivityContent

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ink = LiveInk.ink(colorScheme)
        HStack(spacing: 12) {
            MiniLogoBars(levels: [0.43, 1.0, 0.64], animated: false, sideColor: ink)
                .frame(width: 28, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Ouispr")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(ink)
                // Localised by OuisprApp (`VoiceNoteCopy`), printed as is.
                if let line = note.statusLine ?? note.receivedLine {
                    Text(verbatim: line)
                        .font(.system(size: 13))
                        .foregroundColor(ink.opacity(0.8))
                        .lineLimit(2)
                }
            }
            Spacer()
            VoiceNoteRing(note: note, diameter: 40, lineWidth: 4.5, countSize: 16, ink: ink)
        }
        .padding(14)
        .activityBackgroundTint(nil)
        .activitySystemActionForegroundColor(ink)
    }
}

// MARK: - Mini Logo Bars

/// Compact 3-bar logo for Dynamic Island display.
/// Matches brand proportions: left=43%, center=100% (gradient), right=64%.
///
/// WHY not reusing OuisprLogo from OuisprCore:
/// It now only stands for the voice notes (#620), and boosts side-bar opacity in tiny
/// frames, which the static logo has no reason to do.
///
/// WHY the widths come from OuisprLogoGeometry (#636):
/// it is the app icon's own ratio table, shared with OuisprLogo, so the bars here
/// have the icon's thickness and spacing. The icon's bars and gaps add up to the
/// tallest bar's height (3 × 9 + 2 × 7.5 = 42), so the frame width plays the role
/// of the "height" those ratios are relative to.
struct MiniLogoBars: View {
    let levels: [Float]
    let animated: Bool
    /// The side bars' colour: white on the island, the ink on a light Lock Screen.
    var sideColor: Color = .white

    var body: some View {
        GeometryReader { geo in
            // Floor at 2.5 pt so a bar never thins out to a hairline; when the floor
            // kicks in, the spacing below absorbs the difference instead.
            let barWidth = max(2.5, OuisprLogoGeometry.barWidth(forHeight: geo.size.width))
            // Equals OuisprLogoGeometry.gap(forHeight:) whenever the floor is not hit.
            let spacing = max(0, (geo.size.width - barWidth * 3) / 2)
            // Boost side bar opacity in small frames so bars stay visible
            let isSmall = geo.size.width < 16

            HStack(spacing: spacing) {
                ForEach(0..<min(levels.count, 3), id: \.self) { index in
                    let height = CGFloat(levels[index]) * geo.size.height
                    if index == 1 {
                        // Center bar: brand gradient
                        RoundedRectangle(cornerRadius: barWidth / 2)
                            .fill(LinearGradient(
                                colors: [.ouisprGradientStart, .ouisprGradientEnd],
                                startPoint: .top, endPoint: .bottom
                            ))
                            .frame(width: barWidth, height: max(2, height))
                    } else {
                        // Side bars: white with brand opacity (boosted when small)
                        let opacity: Double = index == 0
                            ? (isSmall ? 0.60 : 0.45)
                            : (isSmall ? 0.80 : 0.65)
                        RoundedRectangle(cornerRadius: barWidth / 2)
                            .fill(sideColor.opacity(opacity))
                            .frame(width: barWidth, height: max(2, height))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            .animation(animated ? .easeInOut(duration: 0.3) : nil, value: levels)
        }
    }
}
