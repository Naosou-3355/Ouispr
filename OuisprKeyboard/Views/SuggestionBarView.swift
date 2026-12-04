// OuisprKeyboard/Views/SuggestionBarView.swift
// Displays up to 3 word/accent suggestions in a horizontal row within the toolbar.
import SwiftUI
import OuisprCore

/// A 3-slot suggestion bar that appears in the toolbar while the user is typing.
///
/// WHY a separate view:
/// The suggestion bar has its own layout logic (equal-width slots, dividers,
/// bold center slot) that would clutter ToolbarView. Extracting it keeps
/// both views focused on a single responsibility.
///
/// WHY .frame(maxWidth: .infinity) per slot:
/// This ensures all slots take equal width regardless of text length,
/// matching Apple's native keyboard suggestion bar layout.
///
/// Visual states per mode:
/// - completions: bold best completion in slot 1, others regular.
/// - corrections: quoted original in slot 0, bold correction in slot 1.
/// - predictions: all slots equal weight.
/// - undoAvailable: slot 0 is the "undo chip" — accent-tinted with an
///   undo arrow icon. It pulses briefly when a correction is applied (#224):
///   autocorrect fires no haptic, so this pulse is the correction feedback.
///   It says both "we corrected this" and "tap here to revert".
struct SuggestionBarView: View {
    let suggestions: [String]
    let mode: SuggestionMode
    let onTap: (Int) -> Void

    /// True during the brief flash of the undo chip right after a correction.
    /// The chip rises to a stronger tint + slight scale, then eases back to
    /// its resting tint (which persists while undo is available).
    @State private var undoPulseActive = false

    var body: some View {
        if suggestions.isEmpty {
            EmptyView()
        } else {
            HStack(spacing: 0) {
                ForEach(Array(suggestions.enumerated()), id: \.offset) { index, suggestion in
                    if index > 0 {
                        // Thin vertical divider between slots (Apple keyboard style)
                        Rectangle()
                            .fill(Color(.systemGray3))
                            .frame(width: 0.5)
                            .padding(.vertical, 8)
                    }

                    Button {
                        onTap(index)
                    } label: {
                        slotLabel(suggestion, at: index)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            // No animation when the suggestions change (audit of 3 Dec 2026, after Emil
            // Kowalski's animation rules): they change on every keystroke, and Apple's bar
            // swaps them instantly. A 0.15 s fade on each key read as lag while typing.
            // The bar leaves the hierarchy between correction and undoAvailable
            // (suggestions are cleared, then repopulated async), so entry into
            // undo mode is usually a fresh onAppear. onChange covers in-place
            // transitions (e.g. predictions -> undoAvailable without emptying).
            .onAppear {
                if mode == .undoAvailable { triggerUndoPulse() }
            }
            .onChange(of: mode) { _, newMode in
                if newMode == .undoAvailable { triggerUndoPulse() }
            }
        }
    }

    // MARK: - Slot rendering

    /// Renders one suggestion slot. The undo chip (slot 0 in undo mode) gets
    /// dedicated styling; all other slots are plain text.
    @ViewBuilder
    private func slotLabel(_ suggestion: String, at index: Int) -> some View {
        if mode == .undoAvailable && index == 0 {
            undoChip(word: suggestion)
        } else {
            // In correction mode:
            //   index 0 = original word in quotes (tapping keeps it as-is)
            //   index 1 = bold correction (auto-applied on space)
            //   index 2 = alternative correction
            // In completion mode:
            //   index 1 = bold (best completion)
            //   others = regular weight
            // In prediction mode:
            //   All equal weight -- no "auto-applied" word, all are suggestions
            // This matches standard iOS keyboard suggestion bar behavior.
            Text(displayText(suggestion, at: index))
                .font(.system(size: 15))
                .fontWeight(fontWeight(at: index))
                .foregroundColor(Color(.label))
                // A long word shrinks a little, then truncates in the middle, and
                // never touches the dividers (1.3 check, capture 03).
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.middle)
                .padding(.horizontal, 6)
        }
    }

    /// The undo control: an ink return arrow and the word as typed, in « ».
    ///
    /// WHY ink and no capsule (Alex, 1 Dec 2026): it was the bar's last control in the
    /// old style (accent fill, accent text, system arrow); it now reads like the three
    /// cells on a selected word (`SelectionCorrectionStrip`), quotes included.
    ///
    /// WHY it still flashes (#224): autocorrect fires no haptic, so the bar is the only
    /// sign that a word was just corrected. The flash is an ink blink, not a tint.
    private func undoChip(word: String) -> some View {
        HStack(spacing: 6) {
            InkUndoArrow()
                .stroke(style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
                .frame(width: 18, height: 15)
                .accessibilityHidden(true)
            Text(verbatim: "\u{00AB}\u{202F}\(word)\u{202F}\u{00BB}")
                .font(.system(size: 15))
                .lineLimit(1)
                // Shrinks before it truncates: « Comtessr » came out « Co…essr »
                // with room to spare (1.3 check, capture 03).
                .minimumScaleFactor(0.75)
                .truncationMode(.middle)
        }
        .foregroundStyle(Color.ouisprInk)
        .opacity(undoPulseActive ? 0.35 : 1)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
    }

    /// Flashes the undo chip: instant rise (reads as an event, not a fade-in),
    /// then a ~0.45s ease back to the resting tint.
    ///
    /// WHY withTransaction for the rise:
    /// The enclosing bar animates on `suggestions` changes; disabling animations
    /// for the rise guarantees the flash starts at full strength immediately.
    private func triggerUndoPulse() {
        var rise = Transaction()
        rise.disablesAnimations = true
        withTransaction(rise) { undoPulseActive = true }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.45)) {
                undoPulseActive = false
            }
        }
    }

    /// In correction mode, the original word (index 0) is shown in quotes
    /// to indicate it's the "as-typed" option. Matches iOS native behavior
    /// where the unquoted bold center word is the one that gets auto-applied.
    private func fontWeight(at index: Int) -> Font.Weight {
        switch mode {
        case .predictions:
            return .regular
        case .undoAvailable:
            return index == 0 ? .semibold : .regular
        default:
            return index == 1 ? .semibold : .regular
        }
    }

    private func displayText(_ suggestion: String, at index: Int) -> String {
        if mode == .corrections && index == 0 {
            // French quotes, as everywhere else in the bar (1.3 audit: “ ” beside « »).
            return "\u{00AB}\u{202F}\(suggestion)\u{202F}\u{00BB}"
        }
        return suggestion
    }
}

/// The undo arrow drawn in the bar's ink style: a line back to the left with its head,
/// turning down on the right. On a 20 × 16 grid, scaled to the frame.
struct InkUndoArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 20, sy = rect.height / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        // The head.
        path.move(to: pt(6.5, 2.5))
        path.addLine(to: pt(2, 7))
        path.addLine(to: pt(6.5, 11.5))
        // The shaft and its turn.
        path.move(to: pt(2, 7))
        path.addLine(to: pt(13, 7))
        path.addCurve(to: pt(13, 15), control1: pt(19, 7), control2: pt(19, 15))
        path.addLine(to: pt(9, 15))
        return path
    }
}
