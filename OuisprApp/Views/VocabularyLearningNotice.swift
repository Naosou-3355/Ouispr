// OuisprApp/Views/VocabularyLearningNotice.swift
// « Ouispr a appris : X → Y », once, when the app is in front after learning (lot 1.11).
import SwiftUI
import UIKit
import OuisprCore

/// Runs automatic learning's app side and says, once, what it learned.
///
/// ### What it does as the app comes forward
///
/// Counts what the keyboard saw the user retouch (`VocabularyLearner.drainKeyboardInbox`)
/// and, when something has been learned since the last notice — here or by a « Bonne
/// version » in the dictation collection — shows a small capsule at the top of the
/// screen for `visibleDuration`.
///
/// ### Why a capsule and not an alert
///
/// Learning is silent by decision (Alex, 28 Nov 2026): nothing waits for the user's
/// answer. The capsule asks nothing, blocks nothing outside itself, and goes on its
/// own; a tap dismisses it early. Cancelling is in Vocabulaire, « Appris
/// automatiquement », where the pair stays listed.
struct VocabularyLearningNoticeModifier: ViewModifier {

    @ObservedObject private var learner = VocabularyLearner.shared

    /// The pairs on screen, or nil for no capsule. Kept apart from the learner's list so
    /// the capsule does not change under the user's eyes when another pair arrives.
    @State private var shown: [VocabularyLearnedPair]?

    /// How long the capsule stays.
    static let visibleDuration: Duration = .seconds(4)

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let shown, let first = shown.first {
                    capsule(first, more: shown.count - 1)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: shown?.map(\.id))
            .onAppear {
                installDictionary()
                learner.pruneVanished()
                presentIfNeeded()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                learner.drainKeyboardInbox()
                presentIfNeeded()
            }
            .onReceive(learner.$learned) { _ in
                presentIfNeeded()
            }
            .task(id: shown?.map(\.id)) {
                guard shown != nil else { return }
                try? await Task.sleep(for: Self.visibleDuration)
                dismiss()
            }
    }

    private func capsule(_ pair: VocabularyLearnedPair, more: Int) -> some View {
        Button(action: dismiss) {
            HStack(spacing: 8) {
                Image(systemName: "text.badge.checkmark")
                    .foregroundColor(.ouisprAccentText)
                Group {
                    if more > 0 {
                        Text("Ouispr learned: \(pair.source) → \(pair.target) (+\(more))",
                             comment: "Automatic vocabulary learning notice; %1$@ is what Ouispr wrote, %2$@ the user's spelling, %3$lld how many more pairs were learned at the same time.")
                    } else {
                        Text("Ouispr learned: \(pair.source) → \(pair.target)",
                             comment: "Automatic vocabulary learning notice, shown once when the app comes forward; %1$@ is what Ouispr wrote, %2$@ the user's spelling.")
                    }
                }
                .font(.ouisprCaption.weight(.medium))
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .ouisprGlass(in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityIdentifier("vocabulary.learned.notice")
    }

    /// Show what has not been announced yet, unless a capsule is up or onboarding is.
    private func presentIfNeeded() {
        guard shown == nil, KeyboardOnboardingGate.isOnboardingCompleted() else { return }
        let pending = learner.unshownPairs
        guard !pending.isEmpty else { return }
        shown = pending
        // Announced once, whether the user reads it or not: the list keeps the pair.
        learner.markNoticesShown()
    }

    private func dismiss() {
        shown = nil
    }

    /// The system dictionary the filter's last two rules ask (see
    /// `VocabularyLearningFilter`), the one the History suggestions use.
    private func installDictionary() {
        guard learner.isKnownWord == nil else { return }
        let dictionary = VocabularySuggestionDictionary(records: [])
        // The learner runs on the main actor, which is where `UITextChecker` is asked.
        learner.isKnownWord = { word in MainActor.assumeIsolated { dictionary.isKnown(word) } }
    }
}

extension View {

    /// Automatic vocabulary learning's app side: counts the keyboard's observations as
    /// the app comes forward and shows « Ouispr a appris » once.
    func vocabularyLearningNotice() -> some View {
        modifier(VocabularyLearningNoticeModifier())
    }
}
