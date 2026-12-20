// OuisprKeyboard/Views/SelectionCorrectionStrip.swift
// Three cells for a selected word the spell checker would correct: keep, correct, memorize.
import SwiftUI
import OuisprCore

/// « mot » | **correction** | 📖 Mémoriser (lot 1.0).
///
/// WHY the suggestion bar's look (equal cells, hairline dividers, the correction in
/// bold, the original in quotes): it is the same decision the keyboard asks about a
/// typed word, so it reads the same. French quotes « » here rather than the bar's “ ”
/// because the cell is a choice in French text, not an autocorrect echo.
///
/// The cells are 44 pt tall frames inside the 36 pt bar, like every other control of
/// the bar: the frame overflows, nothing clips it, and the declared height does not
/// move (#166).
struct SelectionCorrectionStrip: View {
    let term: String
    let correction: String
    let isMemorized: Bool
    let onKeep: () -> Void
    let onCorrect: () -> Void
    let onMemorize: () -> Void
    let onUndoMemorize: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            cell(identifier: "kbd.selection.keep", label: Text("Keep \(term)"), action: onKeep) {
                Text(verbatim: "\u{00AB}\u{202F}\(term)\u{202F}\u{00BB}")
                    .font(.system(size: 15))
            }
            divider
            cell(identifier: "kbd.selection.correct", label: Text("Correct to \(correction)"), action: onCorrect) {
                Text(correction)
                    .font(.system(size: 15, weight: .semibold))
            }
            divider
            cell(
                identifier: isMemorized ? "kbd.selection.memorized" : "kbd.selection.memorize",
                label: isMemorized ? Text("\(term) memorized. Double-tap to undo.") : Text("Memorize \(term)"),
                action: isMemorized ? onUndoMemorize : onMemorize
            ) {
                MemorizeLabel(isMemorized: isMemorized)
                    // Never truncated (Alex, 2026-11-29): the label keeps its width, so the
                    // cell is never narrower than it, and the two others give way first.
                    // The extra inset keeps the glyph's plus off the divider.
                    .fixedSize()
                    .padding(.horizontal, 4)
            }
        }
        .foregroundStyle(Color.ouisprInk)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(.systemGray3))
            .frame(width: 0.5, height: 20)
    }

    private func cell<Content: View>(identifier: String, label: Text, action: @escaping () -> Void,
                                     @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.middle)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(InkCellPressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// The bench's open-book-plus glyph and « Mémoriser », then the same book with its plus
/// turned into a check and « Mémorisé » for the confirmation (Alex, 4 Dec 2026: all ink,
/// nothing in the accent). Keeping the book in both states means the cell does not jump
/// when it flips. Shared by the strip's right cell and the single pill, so the two read
/// as the same action.
struct MemorizeLabel: View {
    let isMemorized: Bool

    var body: some View {
        HStack(spacing: 5) {
            BookPlusGlyph(isChecked: isMemorized)
                .stroke(style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
                .frame(width: 22, height: 18)
                .accessibilityHidden(true)
            Text(isMemorized ? "Memorized" : "Memorize")
                .font(.system(size: 15, weight: .semibold))
        }
        .foregroundStyle(Color.ouisprInk)
    }
}

/// The bench's glyph (« Banc trois cases », right cell): half an open book with a plus,
/// drawn on a 24 × 20 grid and scaled to the frame. A Shape rather than an SF Symbol
/// because no symbol has this exact drawing, and Alex chose this one.
struct BookPlusGlyph: Shape {
    /// Draws a check in the plus's place, once the term is memorized.
    var isChecked = false

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24, sy = rect.height / 20
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        // Left page: top edge curves up, spine at x = 10, bottom edge mirrors the top.
        path.move(to: pt(2, 3.5))
        path.addCurve(to: pt(10, 3.5), control1: pt(4.5, 2.2), control2: pt(7.5, 2.2))
        path.addLine(to: pt(10, 17.5))
        path.addCurve(to: pt(2, 17.5), control1: pt(7.5, 16.2), control2: pt(4.5, 16.2))
        path.closeSubpath()
        // The start of the right page.
        path.move(to: pt(10, 3.5))
        path.addCurve(to: pt(15, 2.5), control1: pt(11.6, 2.7), control2: pt(13.3, 2.4))
        if isChecked {
            // The check, in the plus's box.
            path.move(to: pt(15.5, 10.5))
            path.addLine(to: pt(18.3, 13.3))
            path.addLine(to: pt(23.3, 6.8))
        } else {
            // The plus.
            path.move(to: pt(19.5, 6))
            path.addLine(to: pt(19.5, 14))
            path.move(to: pt(15.5, 10))
            path.addLine(to: pt(23.5, 10))
        }
        return path
    }
}

/// The press feedback of the bar's ink glyphs (lot 1.14): a slight shrink and fade.
private struct InkCellPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
