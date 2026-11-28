// OuisprApp/Views/VocabularyListView.swift
// The one screen custom vocabulary gets (issue #80, decision 11).
import SwiftUI
import OuisprCore

/// The user's terms: what they are called, what the engine writes instead.
///
/// ### One screen, not two (#80 decision 11)
///
/// An entry is a term plus its variants, and splitting "manage terms" from "manage
/// replacements" would ask the user to hold a distinction the data does not make.
/// The list edits both; the add sheet asks two questions.
///
/// ### Why the second field is optional, and says so (#819, after #536)
///
/// #536 measured that a term alone changes nothing: the polish prompt ignored it, and
/// the replacement pass only acts on variants. It made the field required. #819 made it
/// optional again, because a user often does not know yet how Ouispr will misspell a
/// word and had no way to save it at all. What stays from #536 is the honesty: the
/// row says what a term alone does — since lot 1.10 its close spellings are
/// recognised and the keyboard protects it (`VocabularyEntry.hasEffect`) — instead of
/// claiming to replace a variant it does not have.
struct VocabularyListView: View {

    @StateObject private var store = VocabularyStore.shared

    /// The entry being added or edited, or nil when the sheet is closed.
    @State private var editing: VocabularyEditorSubject?

    /// Whether the suggestions from History are open (#512).
    @State private var showSuggestions = false

    /// Confirmation for the destructive reset, on the model of "Reset learned words".
    @State private var showResetConfirmation = false

    /// Set when the store refused a write. It publishes nothing it could not put on
    /// disk, so the row simply stays — and a row that snaps back with no explanation
    /// is the second-worst outcome after one that disappears and returns tomorrow.
    @State private var writeFailed = false

    /// The feature's switch, observed so the content dims and unlocks as it moves
    /// (#216). The same object the switch above writes and the hub row reads.
    @ObservedObject private var switches = ProFeatureSwitches.shared

    /// Observed so an entitlement that changes while this screen is open (Pro lapsing,
    /// the DEBUG force flipped) relocks or unlocks it: `FeatureGate` reads the App
    /// Group, which publishes nothing.
    @EnvironmentObject private var proStatus: ProStatusManager

    /// Whether the terms below the switch are live: `VocabularyAvailability.isEntitled`,
    /// the switch alone since the user's own list became free (Pro offer, 25 Nov 2026).
    /// Off, they stay visible and cannot be edited, since the replacement pass applies
    /// none of them (#216 decision 5).
    private var isAvailable: Bool {
        _ = switches.isOn(.vocabulary)
        return VocabularyAvailability.isEntitled
    }

    /// Whether "Analyze my transcriptions" opens the suggestions, the Pro half of the
    /// feature; without Pro it opens the Ouispr Pro window on it.
    private var suggestionsAreUnlocked: Bool {
        _ = switches.isOn(.vocabulary)
        _ = proStatus.isProActive
        return VocabularyAvailability.suggestionsAreUnlocked
    }

    /// Opens the Ouispr Pro window from the suggestions button.
    @State private var showsPaywall = false

    var body: some View {
        List {
            // The feature's switch, first (#216): this screen is reached from the
            // Ouispr Pro hub's Vocabulary row, which carries no switch of its own.
            ProFeatureSwitchSection(feature: .vocabulary)

            // What the feature does, and its demo (#686).
            // Its own paragraph, like Voice notes: this screen is where the suggestions
            // live, so it names the button that finds them (#829).
            ProFeatureHowItWorksSection(
                feature: .vocabulary,
                explanation: Text("Correct your words in the Ouispr keyboard: it learns them. Tap Analyze my transcriptions: Ouispr compares them with your dictations and suggests terms to accept, edit or ignore. Nothing is added without you, and everything stays on your iPhone. Your terms then correct your dictations automatically.",
                                  comment: "Vocabulary screen: the paragraph of the \"How it works\" card. 'Analyze my transcriptions' is the button further down the same screen (#829)."),
                isAvailable: isAvailable
            )

            Section {
                if store.isEmpty {
                    Text("No terms yet. Add the words Ouispr gets wrong.")
                        .font(.ouisprCaption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(store.entries) { entry in
                        row(entry)
                    }
                    .onDelete { offsets in
                        writeFailed = !store.delete(atOffsets: offsets)
                    }
                }
            } header: {
                Text("Your terms")
            } footer: {
                // Deliberately narrow, and now exactly the whole truth. The sentence
                // before it said Ouispr "corrects these in your transcriptions",
                // which was false for an entry with no variants; the sentence after
                // it named the polish prompt, which #536 measured as doing nothing.
                // A replacement is what the feature does, so it is what the footer
                // describes.
                //
                // Only when some entry has a variant: under a list of terms saved on
                // their own, « these variants » named nothing on screen.
                if writeFailed {
                    Text("Could not save. Your device may be out of storage.")
                        .foregroundColor(.red)
                } else if store.entries.contains(where: \.hasVariants) {
                    Text("When Ouispr writes one of these variants, it is replaced by your spelling.")
                }
            }
            .proFeatureContent(isAvailable: isAvailable)

            // What automatic learning stored, with a one-tap cancel (lot 1.11). Not
            // dimmed with the rest: taking a pair back is a removal, and removals stay
            // open whatever the switch or the entitlement.
            VocabularyLearnedSection()

            Section {
                Button {
                    editing = .new
                } label: {
                    Label("Add a term", systemImage: "plus")
                }
                .disabled(store.isFull)
            } footer: {
                if store.isFull {
                    Text("You have reached the limit of \(VocabularyStore.maxEntries) terms. Delete one to add another.")
                }
            }
            .proFeatureContent(isAvailable: isAvailable)

            // The #512 trial: words from History the vocabulary may be missing.
            // Below **Add a term** because it is another way of adding one.
            Section {
                Button {
                    if suggestionsAreUnlocked {
                        showSuggestions = true
                    } else if PremiumFlags.paywallVisible {
                        showsPaywall = true
                    }
                } label: {
                    HStack {
                        Label("Analyze my transcriptions", systemImage: "text.magnifyingglass")
                        Spacer()
                        // Marked rather than hidden, for #395's reason: a user who
                        // subscribes would otherwise never learn it was there.
                        if !suggestionsAreUnlocked && PremiumFlags.paywallVisible {
                            Text(verbatim: "Pro")
                                .font(.ouisprCaption.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Words from your History that Ouispr may be getting wrong.")
            }
            .proFeatureContent(isAvailable: isAvailable)

            if !store.isEmpty {
                Section {
                    Button("Reset vocabulary", role: .destructive) {
                        showResetConfirmation = true
                    }
                }
                .proFeatureContent(isAvailable: isAvailable)
            }
        }
        .navigationTitle("Vocabulary")
        .navigationBarTitleDisplayMode(.inline)
        // Terms added from the keyboard's pill since the app last came forward
        // (lot 1.10): the list shows them, and an undo there takes one back.
        .onAppear { store.drainKeyboardInbox() }
        // A learned variant the user removed here (a deleted row, Reset) leaves
        // « Appris automatiquement » at once, and is not learned again (lot 1.11).
        .onChange(of: store.entries) { VocabularyLearner.shared.pruneVanished() }
        .toolbar {
            if !store.isEmpty {
                EditButton()
                    .disabled(!isAvailable)
            }
        }
        .sheet(item: $editing) { subject in
            NavigationStack {
                VocabularyEditorView(subject: subject)
            }
        }
        .sheet(isPresented: $showSuggestions) {
            NavigationStack {
                VocabularySuggestionsView()
            }
        }
        .paywallCover(isPresented: $showsPaywall, entry: .feature(.vocabulary))
        .confirmationDialog(
            "Reset vocabulary?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Forget \(store.count) terms", role: .destructive) {
                writeFailed = !store.resetAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every term and every variant will be deleted. Your transcriptions will no longer be corrected.")
        }
    }

    /// One term. Tapping opens the editor; the trailing switch is the per-entry
    /// disable (#80 decision 8), which keeps the entry while stopping its rewrites.
    private func row(_ entry: VocabularyEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                editing = .existing(entry)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.term)
                        .foregroundColor(.primary)
                    // "Replaces:" and not the bare list. The row used to read
                    // `pomme` over `banane` with nothing saying which was which,
                    // and the person who wrote this feature's spec hesitated in
                    // front of it twice. One word carries the direction, and the
                    // second line was already there so the row does not grow.
                    //
                    // The other branches are a term saved on its own (#819, the
                    // keyboard's pill). Since lot 1.10 it is recognised in dictations
                    // through its close spellings and never corrected by the keyboard;
                    // a term too short for the fuzzy pass (`AI`) is only protected.
                    if entry.hasVariants, !entry.contextWords.isEmpty {
                        Text("Replaces: \(entry.variantsLine), near: \(entry.contextLine)")
                            .font(.ouisprCaption)
                            .foregroundColor(.secondary)
                    } else if entry.hasVariants {
                        Text("Replaces: \(entry.variantsLine)")
                            .font(.ouisprCaption)
                            .foregroundColor(.secondary)
                    } else if entry.hasEffect {
                        Text("Recognized in dictations, protected in the keyboard")
                            .font(.ouisprCaption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("Protected in the keyboard")
                            .font(.ouisprCaption)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: Binding(
                get: { entry.isEnabled },
                set: { writeFailed = !store.update(entry.enabled($0)) }
            ))
            .labelsHidden()
            .accessibilityLabel(Text(entry.term))
        }
    }
}

/// What the editor sheet is working on. `Identifiable` so `sheet(item:)` can drive
/// it, and an enum rather than an optional entry plus a boolean because "adding" and
/// "editing nothing" are the same state in that spelling and behave differently.
enum VocabularyEditorSubject: Identifiable {
    case new
    case existing(VocabularyEntry)
    /// A new term started from History (#723): the variant is what the user selected
    /// in a saved transcript, and the term is theirs to type. A vocabulary suggestion
    /// anchored on a word the keyboard learned (#512) also passes that word as `term`,
    /// prefilled; the user can still edit it.
    case observed(variant: String, term: String = "")

    var id: String {
        switch self {
        case .new: return "new"
        case .existing(let entry): return entry.id.uuidString
        case let .observed(variant, term): return "observed-\(term)-\(variant)"
        }
    }

    var entry: VocabularyEntry? {
        switch self {
        case .new, .observed: return nil
        case .existing(let entry): return entry
        }
    }

    /// The variant the sheet opens with, when it was started from History.
    var observedVariant: String? {
        if case let .observed(variant, _) = self { return variant }
        return nil
    }

    /// The term the sheet opens with, when a suggestion already knows it (#512).
    var observedTerm: String? {
        if case let .observed(_, term) = self, !term.isEmpty { return term }
        return nil
    }
}

/// The add and edit sheet: two fields, and nothing else (#80).
struct VocabularyEditorView: View {

    let subject: VocabularyEditorSubject

    @StateObject private var store = VocabularyStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var term: String
    @State private var variantsLine: String
    /// The context words (lot 1.12), one comma-separated line like the variants.
    @State private var contextLine: String

    /// Focus on the term field, set when the sheet opens from History (#723): the
    /// variant is already filled in, so the correct spelling is the one thing left to
    /// type.
    @FocusState private var termIsFocused: Bool

    /// Set when the store refused to write. The sheet then stays open rather than
    /// dismissing over a term that was never stored — losing what the user typed is
    /// the one outcome worse than telling them it failed.
    @State private var saveFailed = false

    init(subject: VocabularyEditorSubject) {
        self.subject = subject
        _term = State(initialValue: subject.entry?.term ?? subject.observedTerm ?? "")
        _variantsLine = State(initialValue: subject.entry?.variantsLine ?? subject.observedVariant ?? "")
        _contextLine = State(initialValue: subject.entry?.contextLine ?? "")
    }

    /// What the two fields would produce, or nil when the term is empty or too long.
    /// Building the real entry rather than validating a copy of its rules keeps the
    /// Save button and the model from ever disagreeing.
    private var candidate: VocabularyEntry? {
        VocabularyEntry(
            term: term,
            variants: VocabularyEntry.variants(fromLine: variantsLine),
            isEnabled: subject.entry?.isEnabled ?? true,
            id: subject.entry?.id ?? UUID(),
            dateAdded: subject.entry?.dateAdded ?? Date(),
            // Carried so an edit does not silently drop them: before lot 1.12 this
            // sheet rebuilt the entry without its context words and its origin.
            contextWords: VocabularyEntry.variants(fromLine: contextLine),
            origin: subject.entry?.origin ?? .manual
        )
    }

    private var duplicatesAnotherTerm: Bool {
        !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && store.contains(term: term, excluding: subject.entry?.id)
    }

    /// The stored entry the variants will join instead of a new one (#723).
    ///
    /// Only for a sheet opened from History. There the user did not come to create a
    /// term, they came to say "Ouispr wrote this": when the spelling they type is one
    /// they already taught Ouispr, refusing it as a duplicate would send them to the
    /// Vocabulary screen to retype the variant by hand, which is the chore #723
    /// exists to remove. The plain **Add a term** sheet keeps refusing the duplicate,
    /// since there the user is creating, and a second entry is a mistake.
    private var mergeTarget: VocabularyEntry? {
        guard subject.observedVariant != nil else { return nil }
        return store.entry(matchingTerm: term)
    }

    /// The entry Save will store: the stored one with the new variants on a merge,
    /// the candidate otherwise.
    private var entryToSave: VocabularyEntry? {
        guard let candidate else { return nil }
        guard let mergeTarget else { return candidate }
        return mergeTarget.addingVariants(candidate.variants)
    }

    /// Whether Save would need a new entry the store has no room for. The list's own
    /// **Add a term** button is disabled at the cap; a sheet opened from History is
    /// not, because a merge still fits, so the refusal is said here.
    private var exceedsLimit: Bool {
        subject.entry == nil && mergeTarget == nil && store.isFull
    }

    /// Whether the second field is still empty, on a sheet the user has started
    /// filling. It drives the explanation under that field, so it stays false on an
    /// untouched new-term sheet, where the general explanation reads better.
    private var variantsMissing: Bool {
        candidate?.hasVariants == false
    }

    private var canSave: Bool {
        guard let candidate, !exceedsLimit else { return false }
        // A term on its own is saved, to watch (#819). A merge still needs a
        // variant: it adds to a stored term, and without one Save would store
        // nothing and close as if it had.
        if mergeTarget != nil { return candidate.hasVariants }
        return !duplicatesAnotherTerm
    }

    var body: some View {
        Form {
            // Both sections carry a header as well as a placeholder, and that is the
            // point: a placeholder disappears the moment the field has text, so once
            // both are filled nothing on screen says which one holds the correct
            // spelling. A header stays.
            Section {
                TextField("Which term?", text: $term)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($termIsFocused)
            } header: {
                Text("The correct spelling")
            } footer: {
                if let mergeTarget {
                    // The merge keeps the entry's switch, as every edit does: the user
                    // set it on that row and this sheet is not where they set it. So
                    // a switched-off term says that its new variant will not apply yet,
                    // rather than letting the next dictation contradict the sheet.
                    if mergeTarget.isEnabled {
                        Text("Already in your vocabulary. This variant will be added to it.")
                    } else {
                        Text("Already in your vocabulary, switched off. The variant is added but applies only once you switch the term back on.")
                            .foregroundColor(.orange)
                    }
                } else if exceedsLimit {
                    Text("You have reached the limit of \(VocabularyStore.maxEntries) terms. Delete one to add another.")
                        .foregroundColor(.red)
                } else if duplicatesAnotherTerm {
                    Text("This term is already in your vocabulary.")
                        .foregroundColor(.red)
                } else {
                    Text("The spelling Ouispr should write.")
                }
            }

            Section {
                TextField("How does Ouispr write it instead?", text: $variantsLine)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } header: {
                Text("What Ouispr writes instead")
            } footer: {
                // Three states, in the order they can occur. The middle one does not
                // block Save (#819): it says, without a warning tint, what a term
                // saved on its own still does (lot 1.10).
                if saveFailed {
                    Text("Could not save. Your device may be out of storage.")
                        .foregroundColor(.red)
                } else if variantsMissing {
                    Text("Optional. Without a misspelling, Ouispr already recognizes close spellings of this term and the keyboard never corrects it. Add one when you spot it.")
                        .foregroundColor(.secondary)
                } else {
                    Text("Separated by commas. Ouispr replaces each of them with your spelling.")
                }
            }

            // Lot 1.12: a variant that is also a real word (« quartier » for
            // « Cartier ») must not be replaced everywhere. Only shown once there is
            // a variant, because a context only conditions a variant.
            if candidate?.hasVariants == true {
                Section {
                    TextField("e.g. ring, watch, jewel", text: $contextLine)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Only near these words")
                } footer: {
                    Text("Optional, separated by commas. When filled, Ouispr replaces only if one of these words is within ten words. Use it when what Ouispr writes is also a real word.")
                }
            }
        }
        .navigationTitle(subject.entry == nil ? "New term" : "Edit term")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if subject.observedVariant != nil { termIsFocused = true }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!canSave)
            }
        }
    }

    private func save() {
        guard let entry = entryToSave else { return }
        // A merge is an update of the stored entry: it keeps its place, its date and
        // its switch, and it cannot grow the file.
        let isNew = subject.entry == nil && mergeTarget == nil
        let stored = isNew ? store.add(entry) : store.update(entry)
        // The store only publishes what it managed to write (#80 review). A refusal
        // here means the file was not updated, so dismissing would show a list that
        // disagrees with the disk and lose the entry at the next launch.
        guard stored else {
            saveFailed = true
            return
        }
        dismiss()
    }
}
