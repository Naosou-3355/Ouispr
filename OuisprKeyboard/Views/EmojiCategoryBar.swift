// OuisprKeyboard/Views/EmojiCategoryBar.swift
import SwiftUI
import AudioToolbox
import OuisprCore

/// The emoji picker's bottom bar, drawn after Apple's (Alex's captures, 1 Dec 2026):
/// ABC | one line icon per section, the current one in a round grey disc | delete.
/// Search lives in the field above the grid, as on Apple's keyboard, not in this bar.
struct EmojiCategoryBar: View {
    let sections: [CategoryInfo]
    let selectedCategoryID: String
    let onSelectCategory: (String) -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    /// Apple's disc: about 30 pt, behind a 19 pt line icon.
    private let discDiameter: CGFloat = 30

    /// The smiley comes from its light drawing, as a template: read under a dark trait,
    /// `face.smiling` came out filled while every other icon stayed a line (1.3 check).
    @ViewBuilder
    private func icon(_ name: String) -> some View {
        if name == "face.smiling", let smiley = UIImage.lineSmiley(
            configuration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)) {
            Image(uiImage: smiley).renderingMode(.template)
        } else {
            Image(systemName: name)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                onDismiss()
            } label: {
                Text("ABC")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Color(.label))
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity)
                    // A touch on fully transparent pixels never reaches the keyboard.
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)

            // The icons share the space left, each one its whole slot to touch.
            // WHY no scroll view: inside one, a tap that moved a little was taken as a
            // scroll and the icon did nothing (1.2 build 67).
            HStack(spacing: 0) {
                ForEach(sections) { section in
                    let isSelected = selectedCategoryID == section.id
                    Button {
                        onSelectCategory(section.id)
                    } label: {
                        icon(section.icon)
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(isSelected ? Color(.label) : Color(.secondaryLabel))
                            .frame(width: discDiameter, height: discDiameter)
                            .background(
                                Circle().fill(isSelected ? Color(.systemGray4) : Color.clear)
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.black.opacity(0.001))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(section.name)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.15), value: selectedCategoryID)

            Button {
                HapticFeedback.keyTapped()
                AudioServicesPlaySystemSound(KeySound.delete)
                onDelete()
            } label: {
                Image(systemName: "delete.backward")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(Color(.label))
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity)
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(Text("Delete"))
        }
        .frame(height: 44)
    }
}
