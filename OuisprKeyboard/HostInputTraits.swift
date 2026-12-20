// OuisprKeyboard/HostInputTraits.swift
// Maps the host text field's UITextInputTraits (read from UITextDocumentProxy)
// to the pure HostFieldPolicy decision in OuisprCore (issue #200).
//
// WHY this split: UIKeyboardType/UITextContentType only exist in UIKit, but the
// policy logic must be unit-testable in OuisprCoreTests (no UIKit on macOS).
// This file is the thin, untestable UIKit shim; the tested logic is in OuisprCore.

import UIKit
import OuisprCore

enum HostInputTraits {

    /// Reads the proxy's traits and evaluates the field policy.
    ///
    /// NOTE: traits are only accurate once the host connection exists
    /// (viewWillAppear onward) — same caveat as needsInputModeSwitchKey.
    /// UITextInputTraits members are optional ObjC requirements, hence the
    /// optional chaining with permissive defaults (missing trait = normal field).
    static func policy(for proxy: UITextDocumentProxy) -> HostFieldPolicy {
        HostFieldPolicy.evaluate(
            keyboard: keyboardKind(proxy.keyboardType),
            content: contentKind(proxy.textContentType),
            autocorrectionDisabled: proxy.autocorrectionType == .no,
            spellCheckingDisabled: proxy.spellCheckingType == .no,
            isSecureEntry: proxy.isSecureTextEntry ?? false
        )
    }

    private static func keyboardKind(_ type: UIKeyboardType?) -> HostFieldPolicy.KeyboardKind {
        switch type {
        case .URL: return .url
        case .emailAddress: return .email
        case .webSearch: return .webSearch
        case .twitter: return .twitter
        case .numberPad, .decimalPad, .asciiCapableNumberPad: return .numeric
        case .phonePad: return .phone
        case .namePhonePad: return .namePhone
        case .asciiCapable: return .asciiCapable
        default: return .standard
        }
    }

    private static func contentKind(_ type: UITextContentType?) -> HostFieldPolicy.ContentKind {
        guard let type = type else { return .none }
        switch type {
        case .username: return .username
        case .password, .newPassword: return .password
        case .URL: return .url
        case .emailAddress: return .email
        case .oneTimeCode: return .oneTimeCode
        default: return .other
        }
    }
}

/// The focused field's return key and bottom-row extras, as Apple's keyboard shows them
/// (1.3 audit: in Safari, Apple's return key turns blue and a « . » key appears; ours
/// stayed a grey ↵ with no « . »).
///
/// WHY a static read at build time: the key views are built once per layout, so the
/// controller sets `current` before it builds, and rebuilds when the field's answer
/// changes (`KeyboardViewController.reloadIfHostFieldChanged`).
struct HostFieldKeys: Equatable {
    enum Return: Equatable {
        case standard, go, search, send, done, next

        /// The glyph on the blue key; nil keeps the plain return arrow.
        var symbolName: String? {
            switch self {
            case .standard: return nil
            case .go, .next: return "arrow.right"
            case .search: return "magnifyingglass"
            case .send: return "arrow.up"
            case .done: return "checkmark"
            }
        }
    }

    var returnKey: Return = .standard
    var addsDot = false
    var addsSlash = false

    /// Read by the layouts and the return key while they are built. Main thread only.
    static var current = HostFieldKeys()

    static func read(_ proxy: UITextDocumentProxy) -> HostFieldKeys {
        var keys = HostFieldKeys()
        switch proxy.returnKeyType ?? .default {
        case .go, .route, .join, .continue: keys.returnKey = .go
        case .search, .google, .yahoo: keys.returnKey = .search
        case .send: keys.returnKey = .send
        case .done: keys.returnKey = .done
        case .next: keys.returnKey = .next
        default: keys.returnKey = .standard
        }
        switch proxy.keyboardType ?? .default {
        case .URL:
            keys.addsDot = true
            keys.addsSlash = true
        case .webSearch:
            keys.addsDot = true
        default:
            break
        }
        return keys
    }
}
