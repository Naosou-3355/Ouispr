// EmojiSearchState.swift
// Whether the emoji picker shows its search, which grows the keyboard by one row.

import Combine
import CoreGraphics

/// Whether the emoji picker shows its search, with its own letters. While it does the
/// keyboard grows by one row, as Apple's does (item 13, Alex 1 Dec 2026: « les ratios
/// exacts d'Apple »).
///
/// WHY its own type and not a property of `KeyboardState`: that file sits at the
/// file_length limit, and this state has a single writer (the picker), a single
/// reader of its changes (the controller), and one link to the area mode, which
/// `KeyboardState.areaMode` keeps by ending the search whenever the picker closes.
///
/// WHY a subject and not `@Published`: the controller changes the declared height in
/// the same turn, before SwiftUI draws the search, for the reason given on
/// `KeyboardState.areaMode`.
final class EmojiSearchState {
    static let shared = EmojiSearchState()

    private(set) var isActive = false {
        didSet {
            guard oldValue != isActive else { return }
            KeyboardState.shared.logProbe("emojiSearch", details: "active=\(isActive) mode=\(KeyboardState.shared.areaMode.rawValue)")
            subject.send(isActive)
        }
    }

    private let subject = PassthroughSubject<Bool, Never>()

    /// Emits on each change only.
    var publisher: AnyPublisher<Bool, Never> { subject.eraseToAnyPublisher() }

    /// The pitch of one letter row of the grid (key plus its margins), set by the
    /// controller each time it computes the height. The search draws its keys at this
    /// pitch so they are the letters' size.
    var letterRowPitch: CGFloat = 54

    /// Called by the picker when its search opens or closes. Ignored outside the
    /// picker, so a late call cannot grow the letters' keyboard.
    func setActive(_ active: Bool) {
        isActive = active && KeyboardState.shared.areaMode == .emoji
    }
}
