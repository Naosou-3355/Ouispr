// OuisprKeyboard/KeyboardViewController+LanguageChange.swift
// The toolbar's language cycle and the panel's layout pick, both a grid rebuild.
import OuisprCore

/// Out of the controller's body, which is at its length limit (SwiftLint
/// `type_body_length`). Moved as is: no behaviour change.
extension KeyboardViewController {

    /// Handles a language cycle from the toolbar's LanguageSwitcherView.
    ///
    /// WHY full rebuild: GiellaKeyboardView (UICollectionView) does not support
    /// hot-swapping its KeyboardDefinition. The cleanest approach is to remove the
    /// old view and create a new one with the updated definition. The ~200ms rebuild
    /// is masked by the language code animation in the toolbar.
    func handleLanguageChange(_ newLang: SupportedLanguage) {
        // 1. Reload suggestion/autocorrect dictionaries for the new language
        suggestionState.setLanguage(newLang.rawValue)

        // 2. Rebuild the keyboard grid with the new layout
        reloadKeyboardLayout()

        PersistentLog.log(.diagnosticProbe(
            component: "KeyboardViewController",
            instanceID: controllerID,
            action: "languageChanged",
            details: "lang=\(newLang.rawValue) layout=\(LayoutType.active.rawValue)"
        ))
    }

    /// Handles a layout pick from the keyboard panel (#272).
    ///
    /// Only the active language's layout is on screen. A layout chosen for one of the
    /// other rows is already stored, and costing the user a ~200 ms grid rebuild to
    /// redraw the same keys is worse than doing nothing.
    func handleLayoutChange(_ layout: LayoutType, for language: SupportedLanguage) {
        guard language == SupportedLanguage.active else { return }

        // The correction scores typos by key distance on the active layout, so the
        // dictionaries are reloaded with the new layout's costs. A no-op if unchanged.
        suggestionState.setLanguage(language.rawValue)
        reloadKeyboardLayout()

        PersistentLog.log(.diagnosticProbe(
            component: "KeyboardViewController",
            instanceID: controllerID,
            action: "layoutChanged",
            details: "lang=\(language.rawValue) layout=\(LayoutType.active.rawValue)"
        ))
    }
}
