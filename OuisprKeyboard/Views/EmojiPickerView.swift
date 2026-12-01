// OuisprKeyboard/Views/EmojiPickerView.swift
import SwiftUI
import AudioToolbox
import OuisprCore

/// Shared model for category bar items (recents + standard categories).
struct CategoryInfo: Identifiable {
    let id: String
    let name: String
    let icon: String
    let representativeEmoji: String?  // nil for recents (uses SF Symbol clock icon)
}

/// The emoji picker, laid out like Apple's (1.2, Alex 30 nov. 2026: « exactement le même
/// système que dans le clavier natif d'Apple »):
/// - one continuous grid scrolling sideways through every section, the section's name
///   above it, the bar's icons following the scroll and jumping to a section on tap;
/// - « Fréquemment utilisés » first, ranked by use (`EmojiUsageRanking`);
/// - a long press on an emoji that takes a skin tone opens the six variants above it,
///   and the tone chosen is remembered for that emoji;
/// - search, ABC and delete as before.
struct EmojiPickerView: View {
    let onEmojiInsert: (String) -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void
    /// Actual available width passed from the parent GeometryReader.
    /// WHY a parameter: In keyboard extensions, UIHostingController may not give
    /// SwiftUI content the full screen width due to safe area or layout margins.
    /// Using the measured parent width guarantees the grid fits without clipping.
    let availableWidth: CGFloat
    /// Actual available height for the picker: the whole keyboard area, the toolbar
    /// included, which the picker replaces as Apple's does.
    let availableHeight: CGFloat

    @State private var recentEmojis: [String] = []
    @State private var preferredTones: [String: String] = [:]
    /// The sections and the grid's copy of them, built once on appear and again when a
    /// tone changes, not on every render: a render happens at each section boundary
    /// while scrolling, and rebuilding ~1,800 emoji there costs frames.
    @State private var sections: [EmojiSection] = []
    @State private var gridSections: [EmojiGridView.Section] = []
    @State private var currentSectionIndex = 0
    @State private var toneChooser: ToneChooser?
    /// The last section jump asked of the grid by the bar's icons.
    @State private var jump: EmojiGridJump?
    @State private var isSearchActive: Bool = false
    @State private var searchText: String = ""
    @State private var showCursor: Bool = true
    @State private var filteredEmojis: [String] = []
    @State private var searchTask: Task<Void, Never>?

    // Layout, measured on Apple's picker (Alex's iPhone, 1 Dec 2026): the search field
    // on top (36 pt capsule), square cells in 8 full columns, the category bar (44 pt).
    private let searchFieldHeight: CGFloat = 36
    private let searchFieldInset: CGFloat = 6
    private let categoryBarHeight: CGFloat = 44
    private let gridSideInset: CGFloat = 4

    private var gridSpace: CGFloat {
        availableHeight - searchFieldHeight - 2 * searchFieldInset - categoryBarHeight
    }

    /// As many rows as keep the cells square, as Apple's are (54 pt on Alex's iPhone).
    /// Apple's picker is taller than its letters and shows four; this one keeps the
    /// letters' height (the declared height is not touched, #166), so on a 6.9" iPhone
    /// it shows three rows of Apple-sized emoji rather than four squeezed ones.
    private var rowCount: Int {
        max(3, min(5, Int((gridSpace / emojiCellWidth).rounded())))
    }

    private var rowHeight: CGFloat {
        max(28, gridSpace / CGFloat(rowCount))
    }

    /// Eight full columns, as on Apple's keyboard.
    private var emojiCellWidth: CGFloat {
        (availableWidth - 2 * gridSideInset) / 8
    }

    /// Apple's glyph fills about two thirds of its cell.
    /// Capped at 32 pt (1.3 check): measured on the 6.9" simulator, glyphs drawn at
    /// 32.4 pt took 112 KB each in CoreText's cache, against 48 KB at 32 pt or less.
    private var emojiFontSize: CGFloat { min(32, min(emojiCellWidth, rowHeight) * 0.6) }

    // MARK: - Sections

    /// Apple's French section names. Smileys and people are one section there.
    private static let sectionTitles: [String: String] = [
        "frequent": "Fréquemment utilisés",
        "smileys": "Smileys et personnes",
        "animals": "Animaux et nature",
        "food": "Nourriture et boissons",
        "activities": "Activités",
        "travel": "Voyages et lieux",
        "objects": "Objets",
        "symbols": "Symboles",
        "flags": "Drapeaux"
    ]

    /// The bar's line icons, Apple's set as close as SF Symbols draws it.
    private static let barIcons: [String: String] = [
        "frequent": "clock",
        "smileys": "face.smiling",
        "animals": "dog",
        "food": "carrot",
        "activities": "soccerball",
        "travel": "car",
        "objects": "lightbulb",
        "symbols": "heart",
        "flags": "flag"
    ]

    private func buildSections() -> [EmojiSection] {
        var result: [EmojiSection] = []
        if !recentEmojis.isEmpty {
            result.append(EmojiSection(id: "frequent", title: Self.sectionTitles["frequent"] ?? "",
                                       icon: "clock", emojis: recentEmojis))
        }
        var merged: [EmojiSection] = []
        for category in EmojiStore.categories {
            if category.id == "people", let last = merged.last, last.id == "smileys" {
                merged[merged.count - 1] = EmojiSection(id: last.id, title: last.title, icon: last.icon,
                                                        emojis: last.emojis + category.emojis)
                continue
            }
            merged.append(EmojiSection(id: category.id, title: Self.sectionTitles[category.id] ?? category.name,
                                       icon: category.icon, emojis: category.emojis))
        }
        return result + merged
    }

    private func rebuildSections() {
        let built = buildSections()
        sections = built
        gridSections = built.map { section in
            EmojiGridView.Section(id: section.id, base: section.emojis,
                                  shown: section.emojis.map(displayed))
        }
    }

    /// The emoji as the grid shows it: with the tone last chosen for it.
    private func displayed(_ emoji: String) -> String {
        preferredTones[emoji] ?? emoji
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            if isSearchActive {
                searchMode
            } else {
                normalMode
            }
        }
        .frame(width: availableWidth, height: availableHeight)
        .clipped()
        // The keyboard grows by one row while the search shows (item 13).
        .onChange(of: isSearchActive) { active in
            EmojiSearchState.shared.setActive(active)
        }
        .onDisappear { EmojiSearchState.shared.setActive(false) }
        .onAppear {
            recentEmojis = RecentEmojis.load()
            preferredTones = RecentEmojis.allPreferredTones()
            rebuildSections()
        }
    }

    // MARK: - Normal mode

    private func insert(_ emoji: String) {
        HapticFeedback.keyTapped()
        onEmojiInsert(emoji)
        RecentEmojis.add(emoji)
    }

    @ViewBuilder
    private var normalMode: some View {
        let sections = self.sections
        let gridSections = self.gridSections

        searchField
            .padding(.horizontal, searchFieldInset + 2)
            .padding(.vertical, searchFieldInset)

        EmojiGridView(
            sections: gridSections,
            rowCount: rowCount,
            cellSize: CGSize(width: emojiCellWidth, height: rowHeight),
            fontSize: emojiFontSize,
            leadingInset: gridSideInset,
            jump: jump,
            onTap: { _, shown in
                if toneChooser != nil {
                    toneChooser = nil
                    return
                }
                insert(shown)
            },
            onLongPress: { base, midX, row in
                guard EmojiSkinTone.acceptsTone(base) else { return }
                HapticFeedback.keyTapped()
                toneChooser = ToneChooser(base: base, midX: midX, row: row)
            },
            onSectionChange: { index in currentSectionIndex = index },
            onUserScroll: { if toneChooser != nil { toneChooser = nil } }
        )
        .frame(width: availableWidth, height: rowHeight * CGFloat(rowCount))
        .overlay { toneChooserOverlay }

        Spacer(minLength: 0)

        EmojiCategoryBar(
            sections: sections.map {
                CategoryInfo(id: $0.id, name: $0.title, icon: Self.barIcons[$0.id] ?? $0.icon,
                             representativeEmoji: nil)
            },
            selectedCategoryID: sections.indices.contains(currentSectionIndex) ? sections[currentSectionIndex].id : "",
            onSelectCategory: { id in
                guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
                HapticFeedback.keyTapped()
                toneChooser = nil
                currentSectionIndex = index
                jump = EmojiGridJump(section: index, token: (jump?.token ?? 0) + 1)
            },
            onDelete: onDelete,
            onDismiss: onDismiss
        )
    }

    /// Apple's field above the grid: a capsule with the magnifier and the prompt. A tap
    /// opens the search.
    private var searchField: some View {
        Button {
            HapticFeedback.keyTapped()
            // The grid is rebuilt on the way back, at its start: the bar must agree.
            toneChooser = nil
            jump = nil
            currentSectionIndex = 0
            isSearchActive = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .regular))
                Text("Search Emoji")
                    .font(.system(size: 17))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(.secondaryLabel))
            .padding(.horizontal, 12)
            .frame(height: searchFieldHeight)
            .background(Capsule(style: .continuous).fill(Self.searchFieldFill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// A light capsule over the keyboard's glass in light mode, a lifted grey in dark.
    static let searchFieldFill = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.14)
            : UIColor.white.withAlphaComponent(0.6)
    })

    // MARK: - Skin tone chooser

    /// The six variants above the pressed emoji, inside the picker (a keyboard cannot
    /// draw outside its frame). Positioned from the grid's scroll offset, which the
    /// chooser closes on, so it never drifts from its emoji.
    @ViewBuilder
    private var toneChooserOverlay: some View {
        if let chooser = toneChooser {
            GeometryReader { geo in
                let variants = EmojiSkinTone.variants(of: chooser.base)
                let cell = min(emojiCellWidth, 44)
                let width = cell * CGFloat(variants.count) + 12
                let height = cell + 10
                // Above the emoji, or below it on the top row.
                let rowTop = CGFloat(chooser.row) * rowHeight
                let y = chooser.row == 0 ? rowTop + rowHeight + height / 2 : rowTop - height / 2
                let rawX = chooser.midX
                let x = min(max(rawX, width / 2 + 4), geo.size.width - width / 2 - 4)
                ZStack {
                    // Tapping anywhere else closes the chooser.
                    Color.black.opacity(0.001)
                        .onTapGesture { toneChooser = nil }
                    HStack(spacing: 0) {
                        ForEach(variants, id: \.self) { variant in
                            Text(variant)
                                .font(.system(size: min(30, cell * 0.8)))
                                .frame(width: cell, height: cell)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(displayed(chooser.base) == variant ? Color(.systemGray4) : Color.clear)
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    RecentEmojis.setPreferredTone(variant, for: chooser.base)
                                    preferredTones = RecentEmojis.allPreferredTones()
                                    rebuildSections()
                                    toneChooser = nil
                                    insert(variant)
                                }
                        }
                    }
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.systemBackground))
                            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                    )
                    .position(x: x, y: y)
                }
            }
        }
    }

    // MARK: - Search mode

    // Search layout, measured on Apple's at 440 pt (item 13, Alex 1 Dec 2026): the field
    // 39 pt tall, 14 pt below the top, 9 pt from the sides, a round 39 pt button beside
    // it; the results in one row; the letters at their full size underneath, the
    // keyboard having grown by one row to hold them (KeyboardViewController).
    /// 4 pt: iOS already draws its own strip above the keyboard (1.4 audit: the field
    /// sat 31 pt below the top with 14, against Apple's 10).
    private let searchTopInset: CGFloat = 4
    private let searchBarHeight: CGFloat = 39
    private let searchSideInset: CGFloat = 9

    /// The letters' pitch, shrunk only where the area cannot hold the field, a usable
    /// results row and four rows (landscape, where the keyboard does not grow).
    private var searchKeyPitch: CGFloat {
        let room = (availableHeight - searchTopInset - searchBarHeight - 36) / 4
        return max(30, min(EmojiSearchState.shared.letterRowPitch, room))
    }

    private var searchResultsHeight: CGFloat {
        max(0, availableHeight - searchTopInset - searchBarHeight - 4 * searchKeyPitch)
    }

    /// Apple's results sit at a 56 pt pitch on a 440 pt screen.
    private var searchResultWidth: CGFloat { availableWidth * 56 / 440 }

    @ViewBuilder
    private var searchMode: some View {
        HStack(spacing: 8) {
            searchInputBar
            Button {
                HapticFeedback.keyTapped()
                closeSearch()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(.label))
                    .frame(width: searchBarHeight, height: searchBarHeight)
                    .background(Circle().fill(Self.searchFieldFill))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Fermer la recherche"))
        }
        .padding(.horizontal, searchSideInset)
        .padding(.top, searchTopInset)

        // Emoji row: recents when empty, results when searching.
        let emojiRow = searchModeEmojis
        let rowHeight = searchResultsHeight
        Group {
            if emojiRow.isEmpty {
                Text("No results")
                    .foregroundColor(.secondary)
                    .font(.system(size: 14))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(emojiRow.enumerated()), id: \.offset) { _, emoji in
                            Button {
                                insert(emoji)
                            } label: {
                                Text(emoji)
                                    // Apple's results are about 35 pt (1.4 audit: 26 at
                                    // 32 pt). Only this row of 30 is drawn this big, so
                                    // CoreText's cache stays small (1.3 check).
                                    .font(.system(size: min(40, rowHeight * 0.9)))
                                    .frame(width: searchResultWidth, height: rowHeight)
                            }
                        }
                    }
                    .padding(.horizontal, searchSideInset - 4)
                }
                .withoutScrollEdgeBlur()
            }
        }
        .frame(width: availableWidth, height: rowHeight)

        EquatableView(content: MiniSearchKeyboard(
            pitch: searchKeyPitch,
            width: availableWidth,
            onCharacter: { searchText.append($0) },
            onDelete: { if !searchText.isEmpty { searchText.removeLast() } },
            onSpace: { searchText.append(" ") },
            // Apple's return goes back to the letters, not to the grid (1.4 audit).
            onDone: {
                closeSearch()
                onDismiss()
            }
        ))
        .frame(height: 4 * searchKeyPitch)
        .onChange(of: searchText) { newValue in
            searchTask?.cancel()
            if newValue.isEmpty {
                filteredEmojis = []
                return
            }
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 100_000_000) // 100ms debounce
                guard !Task.isCancelled else { return }
                let results = performSearch(query: newValue)
                guard !Task.isCancelled else { return }
                filteredEmojis = results
            }
        }
    }

    /// Apple's search opens empty each time (1.4 audit).
    private func closeSearch() {
        searchText = ""
        filteredEmojis = []
        isSearchActive = false
    }

    /// Search bar for search mode with cursor.
    private var searchInputBar: some View {
        HStack(spacing: 0) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(.secondary)
                .padding(.trailing, 6)

            // Cursor at the start, then text or placeholder
            if searchText.isEmpty {
                blinkingCursor
                Text("Search Emoji")
                    .foregroundColor(.secondary)
            } else {
                Text(searchText)
                    .foregroundColor(.primary)
                blinkingCursor
            }

            Spacer(minLength: 0)

            // × clears the text; the round button beside the field closes the search.
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                        .frame(width: 36, height: searchBarHeight)
                        .background(Color.black.opacity(0.001))
                        .contentShape(Rectangle())
                }
                .padding(.trailing, -8)
            }
        }
        .font(.system(size: 17))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: searchBarHeight)
        .background(Capsule(style: .continuous).fill(Self.searchFieldFill))
    }

    private var blinkingCursor: some View {
        Rectangle()
            .fill(Color.accentColor)
            .frame(width: 2, height: 18)
            .opacity(showCursor ? 1 : 0)
            .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: showCursor)
            .onAppear { showCursor.toggle() }
    }

    /// Emojis to show in search mode row.
    /// When nothing typed: recents (or first emojis from catalog if no recents).
    /// When searching: debounced filtered results.
    private var searchModeEmojis: [String] {
        if searchText.isEmpty {
            if recentEmojis.isEmpty {
                return Array(EmojiStore.allEmojis.prefix(30))
            }
            return recentEmojis
        }
        return filteredEmojis
    }

    // MARK: - Search logic (debounced, pre-computed names)

    private func performSearch(query: String) -> [String] {
        let q = query.lowercased()
        let language = AppGroup.defaults.string(forKey: SharedKeys.language) ?? "fr"

        if language == "fr" {
            return searchFrench(query: q)
        } else {
            return searchUnicodeName(query: q)
        }
    }

    private let maxSearchResults = 30

    private func searchFrench(query: String) -> [String] {
        var results: [String] = []
        var seen = Set<String>()

        for (keyword, emojis) in EmojiSearchFR.keywords where keyword.contains(query) {
            for emoji in emojis where !seen.contains(emoji) {
                results.append(emoji)
                seen.insert(emoji)
                if results.count >= maxSearchResults { return results }
            }
        }

        // Fallback to pre-computed Unicode names
        for entry in EmojiStore.allEmojiNames where !seen.contains(entry.emoji) {
            if entry.name.contains(query) {
                results.append(entry.emoji)
                seen.insert(entry.emoji)
                if results.count >= maxSearchResults { return results }
            }
        }
        return results
    }

    private func searchUnicodeName(query: String) -> [String] {
        var results: [String] = []
        for entry in EmojiStore.allEmojiNames where entry.name.contains(query) {
            results.append(entry.emoji)
            if results.count >= maxSearchResults { return results }
        }
        return results
    }
}

// MARK: - Supporting types

/// One section of the grid: « Fréquemment utilisés » or a category.
private struct EmojiSection: Identifiable {
    let id: String
    let title: String
    let icon: String
    let emojis: [String]
}

/// The skin-tone chooser on screen: the emoji pressed, the x of its centre in the
/// picker, and its row.
private struct ToneChooser {
    let base: String
    let midX: CGFloat
    let row: Int
}

/// The emoji search's letters, at the main keyboard's size and spacing (item 13):
/// the pitch of its rows, 6 pt between keys, AZERTY's third row framed by shift and
/// delete, and Apple's bottom row: 123, space, a blue return.
///
/// Each key takes the touches of its whole cell, the gaps around it included, as the
/// main keyboard's do (1.4 audit: a tap between « x » and « c » typed nothing).
/// Equatable so a change of the search text does not redraw it.
private struct MiniSearchKeyboard: View, Equatable {
    let pitch: CGFloat
    let width: CGFloat
    let onCharacter: (String) -> Void
    let onDelete: () -> Void
    let onSpace: () -> Void
    let onDone: () -> Void

    static func == (lhs: MiniSearchKeyboard, rhs: MiniSearchKeyboard) -> Bool {
        lhs.pitch == rhs.pitch && lhs.width == rhs.width
    }

    @State private var isShifted = false
    @State private var showsDigits = false

    /// The grid's 5.5 pt above and below each key, and 3 pt beside it.
    private var keyHeight: CGFloat { pitch - 11 }
    private let gap: CGFloat = 6
    /// The grid's 3.5 pt row inset plus its 3 pt key margin, and the half point left.
    private let sideInset: CGFloat = 7
    private var letterWidth: CGFloat { (width - 2 * sideInset - 9 * gap) / 10 }
    /// Apple's shift and delete: 50 pt beside 37.6 pt letters at 440 pt.
    private var modifierWidth: CGFloat { (letterWidth * 1.33).rounded() }
    /// Apple's 123 and return keys: 102 pt on a 440 pt screen.
    private var bottomKeyWidth: CGFloat { width * 102 / 440 }

    private var letterRows: [[String]] {
        switch LayoutType.active {
        case .azerty:
            return [
                ["a", "z", "e", "r", "t", "y", "u", "i", "o", "p"],
                ["q", "s", "d", "f", "g", "h", "j", "k", "l", "m"],
                ["w", "x", "c", "v", "b", "n"]
            ]
        case .qwerty:
            return [
                ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
                ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
                ["z", "x", "c", "v", "b", "n", "m"]
            ]
        case .qwertz:
            // Read from the shared layout data rather than re-typed here, so the
            // search keyboard cannot drift from the real one (#151).
            return QWERTZLayout.lowercasedLettersRows
        }
    }

    private static let digitRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "€", "&", "@", "\""],
        [".", ",", "?", "!", "'"]
    ]

    private var rows: [[String]] { showsDigits ? Self.digitRows : letterRows }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                HStack(spacing: 0) {
                    if rowIndex == 2 { shiftKey }
                    ForEach(row, id: \.self) { key in
                        let shown = isShifted && !showsDigits ? key.uppercased() : key
                        MiniKeyButton(label: shown, width: letterWidth, cellWidth: letterWidth + gap, height: keyHeight, pitch: pitch) {
                            HapticFeedback.keyTapped()
                            AudioServicesPlaySystemSound(1104)
                            onCharacter(shown)
                            isShifted = false
                        }
                    }
                    if rowIndex == 2 { deleteKey }
                }
                // A short row's ends take the touches up to the edges.
                .frame(maxWidth: .infinity)
                .frame(height: pitch)
                .contentShape(Rectangle())
            }
            bottomRow
                .frame(height: pitch)
        }
        .padding(.horizontal, sideInset - gap / 2)
    }

    private var shiftKey: some View {
        modifierKey(systemName: isShifted ? "shift.fill" : "shift", sound: 1156, alignment: .leading) {
            isShifted.toggle()
        }
        .opacity(showsDigits ? 0 : 1)
        .disabled(showsDigits)
        .accessibilityLabel(Text("Majuscule"))
    }

    private var deleteKey: some View {
        modifierKey(systemName: "delete.backward", sound: 1155, alignment: .trailing, action: onDelete)
            .accessibilityLabel(Text("Supprimer"))
    }

    /// Shift and delete keep Apple's width and take every touch between them and the
    /// letters.
    private func modifierKey(systemName: String, sound: SystemSoundID, alignment: Alignment,
                             action: @escaping () -> Void) -> some View {
        Button {
            HapticFeedback.keyTapped()
            AudioServicesPlaySystemSound(sound)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 18))
                .foregroundColor(Color(.label))
                .frame(width: modifierWidth, height: keyHeight)
                .background(KeyMetrics.letterKeyColor)
                .clipShape(RoundedRectangle(cornerRadius: MiniKeyButton.cornerRadius, style: .continuous))
                .padding(.horizontal, gap / 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                .background(Color.black.opacity(0.001))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func bottomKey<Label: View>(width keyWidth: CGFloat?, sound: SystemSoundID,
                                        action: @escaping () -> Void,
                                        @ViewBuilder label: () -> Label) -> some View {
        Button {
            HapticFeedback.keyTapped()
            AudioServicesPlaySystemSound(sound)
            action()
        } label: {
            label()
                .frame(width: keyWidth, height: keyHeight)
                .frame(maxWidth: keyWidth == nil ? .infinity : nil)
                .clipShape(RoundedRectangle(cornerRadius: MiniKeyButton.cornerRadius, style: .continuous))
                .padding(.horizontal, gap / 2)
                .frame(maxHeight: .infinity)
                .background(Color.black.opacity(0.001))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bottomRow: some View {
        HStack(spacing: 0) {
            bottomKey(width: bottomKeyWidth, sound: 1156, action: {
                showsDigits.toggle()
                isShifted = false
            }, label: {
                Text(showsDigits ? "ABC" : "123")
                    .font(.system(size: 16))
                    .foregroundColor(Color(.label))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(KeyMetrics.letterKeyColor)
            })

            bottomKey(width: nil, sound: 1156, action: onSpace, label: {
                KeyMetrics.letterKeyColor
            })
            .accessibilityLabel(Text("espace"))

            bottomKey(width: bottomKeyWidth, sound: 1156, action: onDone, label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBlue))
            })
            .accessibilityLabel(Text("Terminé"))
        }
    }
}

/// A single key in the mini search keyboard with press popup. The key is drawn at its
/// width and takes the touches of its whole cell.
/// Uses a lightweight ButtonStyle instead of DragGesture for better performance.
private struct MiniKeyButton: View {
    /// The grid's corner radius on iOS 26 (Theme), 8 pt before.
    static var cornerRadius: CGFloat {
        if #available(iOS 26, *) { return 10 }
        return KeyMetrics.keyCornerRadius
    }

    let label: String
    let width: CGFloat
    let cellWidth: CGFloat
    let height: CGFloat
    let pitch: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                // The grid's letters: 25 pt lower case, 22 pt capitals.
                .font(.system(size: label == label.lowercased() ? 25 : 22))
                .foregroundColor(Color(.label))
                .frame(width: width, height: height)
                .background(KeyMetrics.letterKeyColor)
                .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
                .frame(width: cellWidth, height: pitch)
                // A clear area gets no touches in a keyboard extension: near-clear does.
                .background(Color.black.opacity(0.001))
                .contentShape(Rectangle())
        }
        .buttonStyle(MiniKeyButtonStyle(label: label, height: height))
    }
}

private struct MiniKeyButtonStyle: ButtonStyle {
    let label: String
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                Group {
                    if configuration.isPressed {
                        KeyPopup(label: label)
                            .offset(y: -(height + 8))
                    }
                },
                alignment: .top
            )
    }
}

private extension View {
    /// iOS 26 blurs a scroll view's content near the screen's top edge. The results
    /// row now sits there (the toolbar is hidden in emoji mode), and its emoji came out
    /// smeared (1.3 check, captures 15 and 16; absent from 69).
    @ViewBuilder
    func withoutScrollEdgeBlur() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}
