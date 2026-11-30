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
    /// Actual available height for the picker (excludes the toolbar).
    let availableHeight: CGFloat

    @State private var recentEmojis: [String] = []
    @State private var preferredTones: [String: String] = [:]
    @State private var currentSectionIndex = 0
    @State private var toneChooser: ToneChooser?
    /// The grid's scroll offset, read by the long press. A reference, so that scrolling
    /// does not re-render the picker on every frame.
    @State private var gridOffset = GridOffset()
    @State private var isSearchActive: Bool = false
    @State private var searchText: String = ""
    @State private var showCursor: Bool = true
    @State private var filteredEmojis: [String] = []
    @State private var searchTask: Task<Void, Never>?

    // Grid sizing constants
    private let headerHeight: CGFloat = 20
    private let categoryBarHeight: CGFloat = 36
    private let gridLeadingInset: CGFloat = 4

    /// Apple shows five rows; fewer when the keyboard is short, never under 32 pt a row.
    private var rowCount: Int {
        let gridSpace = availableHeight - headerHeight - categoryBarHeight
        return max(3, min(5, Int(gridSpace / 32)))
    }

    private var rowHeight: CGFloat {
        let gridSpace = availableHeight - headerHeight - categoryBarHeight
        return max(28, gridSpace / CGFloat(rowCount))
    }

    private var emojiFontSize: CGFloat { min(32, rowHeight * 0.8) }

    private var gridRows: [GridItem] {
        Array(repeating: GridItem(.fixed(rowHeight), spacing: 0), count: rowCount)
    }

    /// About 8.5 columns on screen, as on Apple's keyboard: the half column at the
    /// edge says the grid scrolls sideways.
    private var emojiCellWidth: CGFloat {
        (availableWidth - gridLeadingInset) / 8.5
    }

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

    private var sections: [EmojiSection] {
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

    /// The x where each section starts in the grid, and the grid's total width.
    private func sectionStarts(_ sections: [EmojiSection]) -> [CGFloat] {
        var starts: [CGFloat] = []
        var x: CGFloat = 0
        for section in sections {
            starts.append(x)
            let columns = (section.emojis.count + rowCount - 1) / rowCount
            x += CGFloat(columns) * emojiCellWidth
        }
        return starts
    }

    /// Only the section on screen and its two neighbours draw their emoji.
    ///
    /// WHY: a lazy grid creates cells as they scroll in but does not release them, and
    /// each glyph holds a CoreText cache (~65 KB): scrolled end to end, all ~1,800 cells
    /// would cost ~140 MB, over the extension's ~50 MB. Cells outside the window draw
    /// nothing, which releases their text, as the 1.0 picker did by showing one
    /// category at a time.
    private func isDrawn(_ sectionIndex: Int) -> Bool {
        abs(sectionIndex - currentSectionIndex) <= 1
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
        .onAppear {
            recentEmojis = RecentEmojis.load()
            preferredTones = RecentEmojis.allPreferredTones()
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
        let starts = sectionStarts(sections)

        // The current section's name, as Apple shows it above the grid.
        HStack {
            Text((sections.indices.contains(currentSectionIndex) ? sections[currentSectionIndex].title : "")
                .uppercased())
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 8)
        .frame(height: headerHeight)

        ScrollViewReader { proxy in
          VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: gridRows, spacing: 0) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { sectionIndex, section in
                        ForEach(Array(section.emojis.enumerated()), id: \.offset) { index, emoji in
                            emojiCell(emoji, sectionIndex: sectionIndex, index: index,
                                      sectionStart: starts[sectionIndex])
                                .id(Self.cellID(section.id, index))
                        }
                        // Pad the section's last column so the next one starts on its own.
                        let filler = (rowCount - section.emojis.count % rowCount) % rowCount
                        ForEach(0..<filler, id: \.self) { fill in
                            Color.clear.frame(width: emojiCellWidth, height: rowHeight)
                                .id("\(section.id)#fill\(fill)")
                        }
                    }
                }
                .padding(.leading, gridLeadingInset)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: EmojiGridOffsetKey.self,
                                               value: -geo.frame(in: .named("emojiGrid")).minX)
                    }
                )
            }
            .coordinateSpace(name: "emojiGrid")
            .onPreferenceChange(EmojiGridOffsetKey.self) { offset in
                let moved = abs(offset - gridOffset.value) > 1
                gridOffset.value = offset
                // The section whose start is nearest before the leading edge.
                let probe = offset + emojiCellWidth
                let index = starts.lastIndex(where: { $0 <= probe }) ?? 0
                if index != currentSectionIndex { currentSectionIndex = index }
                if moved, toneChooser != nil { toneChooser = nil }
            }
            .overlay { toneChooserOverlay }

            EmojiCategoryBar(
                sections: sections.map {
                    CategoryInfo(id: $0.id, name: $0.title, icon: $0.icon, representativeEmoji: nil)
                },
                selectedCategoryID: sections.indices.contains(currentSectionIndex) ? sections[currentSectionIndex].id : "",
                onSelectCategory: { id in
                    guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
                    toneChooser = nil
                    currentSectionIndex = index
                    proxy.scrollTo(Self.cellID(id, 0), anchor: .leading)
                },
                onSearch: { isSearchActive = true },
                onDelete: onDelete,
                onDismiss: onDismiss
            )
          }
        }
    }

    private static func cellID(_ sectionID: String, _ index: Int) -> String {
        "\(sectionID)#\(index)"
    }

    @ViewBuilder
    private func emojiCell(_ emoji: String, sectionIndex: Int, index: Int, sectionStart: CGFloat) -> some View {
        if isDrawn(sectionIndex) {
            Text(displayed(emoji))
                .font(.system(size: emojiFontSize))
                .frame(width: emojiCellWidth, height: rowHeight)
                .contentShape(Rectangle())
                .onTapGesture {
                    if toneChooser != nil {
                        toneChooser = nil
                        return
                    }
                    insert(displayed(emoji))
                }
                .onLongPressGesture(minimumDuration: 0.35) {
                    guard EmojiSkinTone.acceptsTone(emoji) else { return }
                    HapticFeedback.keyTapped()
                    let column = index / rowCount
                    let row = index % rowCount
                    toneChooser = ToneChooser(
                        base: emoji,
                        midX: gridLeadingInset + sectionStart + (CGFloat(column) + 0.5) * emojiCellWidth
                            - gridOffset.value,
                        row: row
                    )
                }
        } else {
            Color.clear.frame(width: emojiCellWidth, height: rowHeight)
        }
    }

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

    @ViewBuilder
    private var searchMode: some View {
        // Search input bar
        searchInputBar
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 1)

        // Emoji row: recents when empty, results when searching.
        let emojiRow = searchModeEmojis
        if emojiRow.isEmpty {
            Text("No results")
                .foregroundColor(.secondary)
                .font(.system(size: 14))
                .frame(height: 38)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) {
                    ForEach(Array(emojiRow.enumerated()), id: \.offset) { _, emoji in
                        Button {
                            insert(emoji)
                        } label: {
                            Text(emoji)
                                .font(.system(size: 30))
                                .frame(width: emojiCellWidth, height: 38)
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 38)
        }

        Spacer(minLength: 0)

        EquatableView(content: MiniSearchKeyboard(
            onCharacter: { searchText.append($0) },
            onDelete: { if !searchText.isEmpty { searchText.removeLast() } },
            onSpace: { searchText.append(" ") }
        ))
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

    /// Search bar for search mode with cursor.
    private var searchInputBar: some View {
        let barWidth = availableWidth - 16 // 8pt margin each side
        return HStack(spacing: 0) {
            Image(systemName: "magnifyingglass")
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

            // × button: clears text if any, closes search if empty
            Button {
                if searchText.isEmpty {
                    isSearchActive = false
                } else {
                    searchText = ""
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .frame(width: barWidth)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(.systemGray6))
        )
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

/// How far the grid has scrolled, in points.
private struct EmojiGridOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private final class GridOffset {
    var value: CGFloat = 0
}

/// Mini keyboard for emoji search with key popups and haptic feedback.
/// Uses 40pt key height to fit within the emoji picker without clipping.
/// Equatable to prevent re-renders when search text changes (layout is static).
private struct MiniSearchKeyboard: View, Equatable {
    let onCharacter: (String) -> Void
    let onDelete: () -> Void
    let onSpace: () -> Void

    static func == (lhs: MiniSearchKeyboard, rhs: MiniSearchKeyboard) -> Bool {
        true // Layout never changes, only closures differ
    }

    private let keyHeight: CGFloat = 34

    private var rows: [[String]] {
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

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                HStack(spacing: 4) {
                    ForEach(row, id: \.self) { letter in
                        MiniKeyButton(label: letter, height: keyHeight) {
                            HapticFeedback.keyTapped()
                            AudioServicesPlaySystemSound(1104)
                            onCharacter(letter)
                        }
                    }
                    if rowIndex == 2 {
                        Button {
                            HapticFeedback.keyTapped()
                            AudioServicesPlaySystemSound(1155)
                            onDelete()
                        } label: {
                            Image(systemName: "delete.backward")
                                .font(.system(size: 18))
                                .frame(maxWidth: .infinity)
                                .frame(height: keyHeight)
                                .background(KeyMetrics.letterKeyColor)
                                .cornerRadius(KeyMetrics.keyCornerRadius)
                        }
                        .foregroundColor(Color(.label))
                    }
                }
            }
            Button {
                HapticFeedback.keyTapped()
                AudioServicesPlaySystemSound(1156)
                onSpace()
            } label: {
                Text("space")
                    .font(.system(size: 16))
                    .frame(maxWidth: .infinity)
                    .frame(height: keyHeight)
                    .background(KeyMetrics.letterKeyColor)
                    .cornerRadius(KeyMetrics.keyCornerRadius)
            }
            .foregroundColor(Color(.label))
        }
        .padding(.horizontal, KeyMetrics.rowSidePadding)
        .padding(.bottom, 2)
    }
}

/// A single key in the mini search keyboard with press popup.
/// Uses a lightweight ButtonStyle instead of DragGesture for better performance.
private struct MiniKeyButton: View {
    let label: String
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 22))
                .foregroundColor(Color(.label))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(KeyMetrics.letterKeyColor)
                .cornerRadius(KeyMetrics.keyCornerRadius)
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
