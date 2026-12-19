// OuisprApp/Views/VocabularyLearnedSection.swift
// « Appris automatiquement »: what automatic learning stored, each with a one-tap cancel (lot 1.11).
import SwiftUI
import OuisprCore

/// The vocabulary screen's list of learned pairs.
///
/// Learning asks nothing (Alex, 28 Nov 2026), so this is where the user can take a pair
/// back: one tap on « Annuler » removes the variant (and the entry, when learning
/// created it) and the pair is never learned again. Absent when nothing was learned.
struct VocabularyLearnedSection: View {

    @ObservedObject private var learner = VocabularyLearner.shared

    /// Set when the vocabulary refused the write behind a cancel.
    @State private var cancelFailed = false

    var body: some View {
        if !learner.learned.isEmpty {
            Section {
                ForEach(learner.learned) { pair in
                    row(pair)
                }
            } header: {
                Text("Learned automatically",
                     comment: "Vocabulary screen: header of the pairs Ouispr learned from the user's corrections (lot 1.11).")
            } footer: {
                if cancelFailed {
                    Text("Could not save. Your device may be out of storage.")
                        .foregroundColor(.red)
                } else {
                    Text("Ouispr learns a correction once you have made it in two dictations. Cancel one and it is never learned again.",
                         comment: "Vocabulary screen: footer of « Learned automatically ».")
                }
            }
            .accessibilityIdentifier("vocabulary.learned.section")
        }
    }

    private func row(_ pair: VocabularyLearnedPair) -> some View {
        HStack(spacing: 12) {
            // Verbatim: two spellings and an arrow, nothing to translate.
            Text(verbatim: "\(pair.source) → \(pair.target)")
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Cancel", role: .destructive) {
                cancelFailed = !learner.cancel(pair.id)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Cancel \(pair.source) → \(pair.target)",
                                     comment: "VoiceOver label of the cancel button on a learned vocabulary pair; %1$@ is what Ouispr wrote, %2$@ the user's spelling."))
            .accessibilityIdentifier("vocabulary.learned.cancel.\(pair.source)")
        }
    }
}
