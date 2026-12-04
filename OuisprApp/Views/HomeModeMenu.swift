// OuisprApp/Views/HomeModeMenu.swift
// Home's mode button: the mode's name under the character, « Normal ⌄ », in a bold
// whisper of ink. On iOS 26 it stretches up into the mode tile; below, it opens the
// system menu.
import SwiftUI
import OuisprCore

// MARK: - Button and menu

/// The mode of the next dictation, said under the character and chosen there
/// (« Banc Ouispr épuré », Alex, 27 Nov 2026, « Le nom sous le personnage »): the name
/// and a small chevron are one button, and a tap opens iOS's own menu.
///
/// It replaces the glass circle at the top left and the glass menu it stretched into.
/// The mode was said twice, by the circle's glyph and by the line under « Prêt à
/// dicter »; it is now said once, where the eye already is (Apple HIG, Pop-up buttons:
/// the button shows the current choice).
///
/// LOT 1.3 (Alex, 27 Nov 2026: « ○ Aucun ⌄ ne veut rien dire »): no mode is « Normal »
/// now, the button says « Mode » before the name and sits in a glass capsule, and the menu
/// has a title and a line under each mode saying what it does — the pattern of ChatGPT's
/// and Claude's model pickers and of Apple's pull-down buttons (HIG, Pull-down buttons:
/// a title, an icon and a short description per item).
///
/// LOT 1.13 (Alex, 29 Nov 2026, « Banc bouton du mode » and « Banc menu du mode »: « plus
/// épuré et élégant », the menu « brut »): the button lost its glass, « Mode » and its
/// glyph, and reads as the name alone in bold ink at 50 %, with a thin chevron. The menu
/// lost its title, its glyphs and the transcription style (which now lives in Réglages
/// only); each row keeps its name and two or three words, and the tick on the mode that
/// runs.
///
/// LOT 1.13, the tile (Alex, 29 Nov 2026, « Banc menu du mode vers le haut »: « que la
/// tuile apparaisse vers le haut… tout conserver au sein de la même tuile »): on iOS 26 the
/// button no longer opens the system menu. It grows upward into a glass tile holding the
/// same rows (`HomeModeTile`). The system menu cannot be told to open upward: iOS places it
/// below a button that sits mid-screen, and `menuOrder` only orders its items. Below iOS
/// 26, which has no Liquid Glass, the system menu stays.
///
/// The menu: Normal, then the pinned modes, then the Ouispr Pro row for a non-subscriber —
/// the keyboard fan's rows (`SmartModeHomePicker`) — then the default mode as a submenu.
///
/// WHY the default is a submenu and no longer a long press on a row: the system menu
/// gives its rows a tap and nothing else. A submenu is the system's way to set a second
/// value from the same menu, and it is one more tap, not a hidden gesture.
struct HomeModeMenu: View {
    /// The rows, resolved by Home when it last read the App Group.
    let picker: SmartModeHomePicker
    /// The mode the next dictation runs, the button's label.
    let mode: SmartMode?
    let defaultIdentifier: String?
    let onChoose: (SmartModeFanEntry) -> Void
    let onSetDefault: (SmartModeFanEntry) -> Void
    /// Whether the tile is open (iOS 26). Home draws the tile above everything else, from
    /// this button's frame (`HomeModeTileAnchor`), so it can grow over the character.
    @Binding var isTileOpen: Bool

    var body: some View {
        if #available(iOS 26, *) {
            tileButton
        } else {
            systemMenu
        }
    }

    /// The button that opens the tile. While the tile is up, the tile carries this same
    /// label at this same spot, so the button steps aside: hidden, and out of VoiceOver.
    private var tileButton: some View {
        Button {
            isTileOpen = true
        } label: {
            HomeModeLabel(mode: mode, pointsUp: false)
        }
        .buttonStyle(GlassPressStyle(pressedScale: 1, pressedOpacity: 0.4))
        .anchorPreference(key: HomeModeTileAnchor.self, value: .bounds) { $0 }
        .opacity(isTileOpen ? 0 : 1)
        .accessibilityHidden(isTileOpen)
        .accessibilityIdentifier("home.mode")
    }

    private var systemMenu: some View {
        Menu {
            // No title (HIG, Pull-down buttons: a menu title only when it adds meaning —
            // the button already says what is chosen). When modes cannot run, the reason
            // comes first, ahead of the rows it greys out.
            Section {
                if let reason = picker.unavailableReason {
                    Text(verbatim: HomeSmartModeCopy.reasonText(reason))
                }
                ForEach(picker.entries) { entry in
                    row(entry)
                }
            }

            // At the menu's foot: the default the app returns to after each dictation.
            // The transcription style is set in Réglages only (lot 1.13): it applies to
            // every dictation and is rarely changed, while the mode changes often.
            if let choices = defaultChoices {
                Section {
                    Picker(selection: defaultSelection(in: choices)) {
                        ForEach(choices) { entry in
                            Text(verbatim: HomeSmartModeCopy.shortName(of: entry)).tag(entry.id)
                        }
                    } label: {
                        Label("Default mode", systemImage: "pin")
                    }
                    .pickerStyle(.menu)
                }
            }
        } label: {
            HomeModeLabel(mode: mode, pointsUp: false)
        }
        .menuOrder(.fixed)
        .accessibilityIdentifier("home.mode")
    }

    private func row(_ entry: SmartModeFanEntry) -> some View {
        let selected = picker.effectiveIdentifier == entry.id
        return Button {
            onChoose(entry)
        } label: {
            // A system menu row reads the label's direct children: the first text is the
            // title, a second text the subtitle, the image the glyph. Inside a `Label` the
            // second text was dropped (measured on iOS 26.3, lot 1.3). No glyph since lot
            // 1.13: only the tick, on the mode that runs.
            Text(verbatim: HomeSmartModeCopy.shortName(of: entry))
            // The tag first when there is one (« PRO », « Off »), then what the mode does.
            if let subtitle = subtitle(of: entry) {
                Text(verbatim: subtitle)
            }
            if selected {
                Image(systemName: "checkmark")
            }
        }
        .disabled(!picker.canChoose(entry))
    }

    private func subtitle(of entry: SmartModeFanEntry) -> String? {
        HomeSmartModeCopy.subtitle(of: entry, in: picker)
    }

    private var defaultChoices: [SmartModeFanEntry]? {
        HomeSmartModeCopy.defaultChoices(in: picker)
    }

    private func defaultSelection(in choices: [SmartModeFanEntry]) -> Binding<String> {
        Binding(
            get: { HomeSmartModeCopy.defaultEntry(defaultIdentifier, in: choices).id },
            set: { id in
                guard let entry = choices.first(where: { $0.id == id }) else { return }
                onSetDefault(entry)
            }
        )
    }
}

// MARK: - Label

/// « Normal ⌄ »: the name in bold ink at 50 % and a thin chevron, no background. The
/// tile ends with the same label, its chevron turned up, at the button's very spot.
///
/// WHY 50 % passes: Apple asks 4.5:1 up to 17 pt but 3:1 for bold text (HIG,
/// Accessibility). Measured on the plain background: 3.4:1 light, 4.9:1 dark.
/// Increase Contrast gives full ink.
struct HomeModeLabel: View {
    let mode: SmartMode?
    /// Up while the tile is open: the chevron says which way it folds back.
    let pointsUp: Bool

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: HomeSmartModeCopy.name(of: mode))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.ouisprInk.opacity(contrast == .increased ? 1 : 0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Image(systemName: pointsUp ? "chevron.up" : "chevron.down")
                .font(.caption2.weight(.regular))
                .imageScale(.small)
                .foregroundStyle(Color.ouisprTextTertiary)
        }
        .padding(.horizontal, 10)
        // Apple's 44 pt minimum touch target (HIG, Accessibility), with nothing drawn
        // around it: the label dims on press.
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        // On the label, not on the `Menu`: set there, VoiceOver read the button with no
        // name at all (measured on iOS 26.3, 27 Nov 2026).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Dictation mode"))
        .accessibilityValue(Text(HomeSmartModeCopy.name(of: mode)))
    }
}

// MARK: - Copy

/// The words the mode button, its menu and the mic's VoiceOver value share.
enum HomeSmartModeCopy {

    /// The line under a row's name: the tag first when there is one (« PRO », « Off »),
    /// then what the mode does.
    static func subtitle(of entry: SmartModeFanEntry, in picker: SmartModeHomePicker) -> String? {
        let parts = [tagLabel(picker.tag(for: entry)), summary(of: entry)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The rows a default may be: the armable ones, without Ouispr Pro. Nil when there
    /// is nothing to choose between, the same rule as Réglages.
    static func defaultChoices(in picker: SmartModeHomePicker) -> [SmartModeFanEntry]? {
        guard !picker.offersProUpgrade, picker.modesAreArmable else { return nil }
        let entries = picker.entries.filter { $0 != .pro }
        return entries.count > 1 ? entries : nil
    }

    /// The default's row, as the menu and the tile show it: the default since unpinned
    /// reads as Normal, as in Réglages.
    static func defaultEntry(_ identifier: String?, in choices: [SmartModeFanEntry]) -> SmartModeFanEntry {
        let id = identifier ?? SmartModeFanEntry.normal.id
        return choices.first { $0.id == id } ?? .normal
    }

    /// A mode's name as Home and Réglages show it: « Rédigé », « Liste »,
    /// « Traduire → EN », or « Normal » for no mode (« Aucun » until lot 1.3: it named
    /// an absence, Normal names what the dictation does, and is the keyboard's word).
    ///
    /// Not the fan's names: the keyboard's 46 pt rows keep « → EN » and « Normal »,
    /// while a menu row has the width for a verb (validated sheet, 25 Nov 2026). Only
    /// the display changes; the stored identifiers do not.
    static func name(of mode: SmartMode?) -> String {
        mode.map(SmartModeListView.listName(for:))
            ?? String(
                localized: "Normal",
                comment: "The Smart Mode fan row that clears the armed mode and returns to the free polish. Same text as the keyboard's (#679)."
            )
    }

    /// What a mode does, in two or three words, under its name in the menu (lot 1.13:
    /// the one-line sentences of lot 1.3 made the menu heavy). Nil for a mode the app
    /// does not know (a later build's) and for the Ouispr Pro row.
    static func summary(of entry: SmartModeFanEntry) -> String? {
        switch entry {
        case .pro:
            return nil
        case .normal:
            return String(localized: "Cleaned up, nothing more", comment: "Under « Normal » in Home's mode menu, two or three words (lot 1.13).")
        case .mode(let mode):
            switch mode.id {
            case SmartModeCatalogue.structuredIdentifier:
                return String(localized: "Ready to send", comment: "Under « Rédigé » in Home's mode menu, two or three words (lot 1.13).")
            case SmartModeCatalogue.notesIdentifier:
                return String(localized: "Key points", comment: "Under « Liste » in Home's mode menu, two or three words (lot 1.13).")
            case SmartModeCatalogue.messageIdentifier:
                return String(localized: "Short and direct", comment: "Under « Message » in Home's mode menu, two or three words (lot 1.13).")
            case SmartModeCatalogue.summaryIdentifier:
                return String(localized: "The gist", comment: "Under « Résumé » in Home's mode menu, two or three words (lot 1.13).")
            case let id where id.hasPrefix("translate."):
                return translationSummary(of: id)
            default:
                return nil
            }
        }
    }

    /// « En anglais » for `translate.en`: the target language's name in the language the
    /// app is shown in. « Traduit » when the system has no name for the code.
    ///
    /// WHY the bundle's localization and not `Locale.current`: on a German device the app
    /// falls back to English, and `Locale.current` would name the language in German
    /// (« In Englisch »).
    static func translationSummary(of identifier: String) -> String {
        let code = String(identifier.dropFirst("translate.".count))
        let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        guard let language = appLocale.localizedString(forLanguageCode: code) else {
            return String(localized: "Translated", comment: "Under a « Traduire » mode in Home's mode menu when the target language has no name (lot 1.13).")
        }
        return String(localized: "In \(language)", comment: "Under a « Traduire » mode in Home's mode menu: the target language, lowercase in French, « En anglais » (lot 1.13).")
    }

    /// A menu row's name, the Ouispr Pro row included.
    static func shortName(of entry: SmartModeFanEntry) -> String {
        if case .pro = entry { return "Ouispr Pro" }
        return name(of: entry.smartMode)
    }

    /// The word a fan tag says. Nil for the effective row and for no tag.
    static func tagLabel(_ tag: SmartModeFanRowTag?) -> String? {
        switch tag {
        case .inactive:
            return String(
                localized: "Off",
                comment: "Marker on the Smart Mode fan row the user armed, when that mode will not run and the dictation goes in as Normal."
            )
        case .pro:
            return String(
                localized: "PRO",
                comment: "Tag on a Smart Mode fan row that is behind the Ouispr Pro subscription. Identical in French today, and in the catalog so a future locale can change it."
            )
        case .effective, nil:
            return nil
        }
    }

    /// Why no mode may be armed, in the app's words.
    ///
    /// The keyboard's `localizedReason` is the model and cannot be called from here: it
    /// lives in the other target, whose string catalog is its own. Where the app already
    /// has a sentence for the reason it is reused; the rest are the keyboard's sentences.
    /// `.notSubscribed` never reaches here with a sentence to say — the Ouispr Pro sector
    /// is the message, and with nothing on sale the menu does not exist.
    static func reasonText(_ reason: SmartModeUnavailableReason) -> String {
        switch reason {
        case .appleIntelligenceNotEnabled:
            return String(localized: "Turn on Apple Intelligence in iOS Settings to use Smart Modes.")
        case .modelNotReady:
            return String(
                localized: "Apple Intelligence is still downloading. Smart Modes will work once it finishes.",
                comment: "Shown in the Smart Mode fan while the on-device model is downloading."
            )
        case .deviceNotEligible:
            return String(localized: "Smart Modes need Apple Intelligence, which this iPhone does not support. Your choices are saved for a device that does.")
        case .osTooOld:
            return String(
                localized: "Smart Modes need iOS 26 or later.",
                comment: "Shown in the Smart Mode fan when the OS predates Apple Foundation Models."
            )
        case .sdkMissing:
            return String(
                localized: "Smart Modes are not available in this build.",
                comment: "Shown in the Smart Mode fan when the build has no FoundationModels SDK."
            )
        case .engineRefusing:
            return String(
                localized: "Apple Intelligence is busy right now. Smart Modes will come back shortly.",
                comment: "Shown in the Smart Mode fan while the process is rate-limited."
            )
        case .switchedOff:
            return String(localized: "Smart Modes are off. Your modes are kept for when you turn them back on.")
        case .notSubscribed, .other:
            return String(
                localized: "Smart Modes are unavailable right now.",
                comment: "Shown in the Smart Mode fan for an unavailability reason this build does not recognise."
            )
        }
    }
}
