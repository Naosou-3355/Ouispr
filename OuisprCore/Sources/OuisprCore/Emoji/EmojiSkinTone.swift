// EmojiSkinTone.swift
// Skin tones for the emoji picker's long press, as on Apple's keyboard.

import Foundation

/// The five Fitzpatrick skin-tone modifiers and how to apply them to an emoji.
///
/// WHY the Unicode property and not a list: `Emoji_Modifier_Base` is the standard's own
/// answer to « does this emoji take a skin tone », and Swift exposes it per scalar
/// (`isEmojiModifierBase`), so the picker follows the system's emoji set with no table
/// to keep up to date.
public enum EmojiSkinTone {

    /// U+1F3FB … U+1F3FF, light to dark, in the order Apple's chooser shows them.
    public static let modifiers: [Unicode.Scalar] =
        (UInt32(0x1F3FB)...UInt32(0x1F3FF)).compactMap { Unicode.Scalar($0) }

    private static let variationSelector16: Unicode.Scalar = "\u{FE0F}"

    /// Whether the emoji accepts a skin tone: exactly one scalar of it is a modifier
    /// base, and it carries no tone yet.
    ///
    /// WHY exactly one: emoji with two people (🧑‍🤝‍🧑, 👩‍❤️‍👨) take one tone per person,
    /// a two-step choice the picker does not offer; they stay yellow, as they do
    /// in the first step of Apple's chooser.
    public static func acceptsTone(_ emoji: String) -> Bool {
        let scalars = emoji.unicodeScalars
        guard !scalars.contains(where: { modifiers.contains($0) }) else { return false }
        return scalars.filter { $0.properties.isEmojiModifierBase }.count == 1
    }

    /// `emoji` with `modifier` right after its modifier base (and its variation
    /// selector dropped, which a modifier replaces). Unchanged if it takes no tone.
    public static func apply(_ modifier: Unicode.Scalar, to emoji: String) -> String {
        guard acceptsTone(emoji), modifiers.contains(modifier) else { return emoji }
        var result = String.UnicodeScalarView()
        var pendingAfterBase = false
        for scalar in emoji.unicodeScalars {
            if pendingAfterBase {
                pendingAfterBase = false
                result.append(modifier)
                if scalar == variationSelector16 { continue }
            }
            result.append(scalar)
            if scalar.properties.isEmojiModifierBase { pendingAfterBase = true }
        }
        if pendingAfterBase { result.append(modifier) }
        return String(result)
    }

    /// What the chooser shows: the emoji as is, then its five tones.
    public static func variants(of emoji: String) -> [String] {
        guard acceptsTone(emoji) else { return [emoji] }
        return [emoji] + modifiers.map { apply($0, to: emoji) }
    }
}
