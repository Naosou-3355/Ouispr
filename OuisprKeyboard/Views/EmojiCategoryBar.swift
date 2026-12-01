// OuisprKeyboard/Views/EmojiCategoryBar.swift
import SwiftUI
import AudioToolbox
import OuisprCore

/// Bottom bar for emoji picker matching Apple/SuperWhisper style:
/// ABC button (left) | search icon | category icons (center) | delete button (right).
/// Icons act as bookmarks into the continuous horizontal emoji grid.
/// Search is 36 pt, not 44: the bar is 36 pt high and must leave room for nine icons.
struct EmojiCategoryBar: View {
    let sections: [CategoryInfo]
    let selectedCategoryID: String
    let onSelectCategory: (String) -> Void
    let onSearch: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            // ABC button — return to letter keyboard (fixed left)
            Button {
                onDismiss()
            } label: {
                Text("ABC")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Color(.label))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(maxHeight: .infinity)
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
            }
            .fixedSize()

            // Search button
            Button {
                HapticFeedback.keyTapped()
                onSearch()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Color(.label))
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
            }
            .fixedSize()

            // Category icons, sharing the space left, each one its whole slot to touch.
            // WHY no scroll view: inside one, a tap that moved a little was taken as a
            // scroll and the icon did nothing (1.2 build 67).
            HStack(spacing: 0) {
                ForEach(sections) { section in
                    let isSelected = selectedCategoryID == section.id
                    Button {
                        onSelectCategory(section.id)
                    } label: {
                        Group {
                            if let emoji = section.representativeEmoji {
                                Text(emoji)
                                    .font(.system(size: 20))
                            } else {
                                Image(systemName: section.icon)
                                    .font(.system(size: 16))
                                    .foregroundColor(isSelected ? Color(.label) : Color(.secondaryLabel))
                            }
                        }
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color(.systemGray4) : Color.clear)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // A touch on fully transparent pixels never reaches the
                        // keyboard; `contentShape` alone did not help (build 68).
                        .background(Color.black.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(section.name)
                }
            }
            .frame(maxWidth: .infinity)

            // Delete button (fixed right)
            Button {
                HapticFeedback.keyTapped()
                AudioServicesPlaySystemSound(KeySound.delete)
                onDelete()
            } label: {
                Image(systemName: "delete.backward")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color(.label))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(maxHeight: .infinity)
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
            }
            .fixedSize()
        }
        .frame(height: 36)
    }
}
