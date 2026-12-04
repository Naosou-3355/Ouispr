# Add to vocabulary from the keyboard

- **ID:** `vocabulary.keyboard-add`
- **Tier:** Gratuit (the user's own list is free since the Pro offer of 25 Nov 2026; needs the « Vocabulaire » switch on and Full Access)
- **Targets:** OuisprKeyboard + OuisprCore + OuisprApp
- **Screens:** `kbd.vocabulary-add`, `kbd.vocabulary-added`, `kbd.selection-strip`, `kbd.selection-memorized`, `kbd.selection-corrected`, `app.pro.vocabulary` — see [screens.md](screens.md)

## Sub-features

- `vocabulary.keyboard-add.offer`: select a word (one to three words, 40 characters at most, with letters) in any app with the Ouispr keyboard: the toolbar's centre slot shows the open-book-plus glyph and « Mémoriser » (id `kbd.vocabulary.add`; « Ajouter au vocabulaire + » until lot 1.0), left of the mic, ☰ kept. When the spell checker would correct the word, the three-cell strip below takes its place. Never for a password field, text across lines, a link, an e-mail address or `@handle`, a number (`2026`, `12h30`), or a term already stored (ignoring case). Edge punctuation is dropped, case kept (`« Ouispr ».` → `Ouispr`). Rules: `VocabularySelectionCandidate`.
- `vocabulary.keyboard-add.added`: one tap stores the term — as a request in the App Group (`VocabularyInbox/Adds/<id>.json`), applied by OuisprApp when it next comes forward or opens Vocabulaire — and the pill reads « Mémorisé ✓ » (id `kbd.vocabulary.added`; « Ajouté ✓ » until lot 1.0) for 1.5 s, with a light haptic. The term works at once: the keyboard stops correcting it and offers it as a completion, and the next dictation recognises it, before the app has drained the request.
- `vocabulary.keyboard-add.undo`: a tap on « Mémorisé ✓ » takes the add back (`VocabularyInbox/Undos/<id>.json`), and the pill offers the word again.
- `vocabulary.keyboard-add.strip` (lot 1.0): a single word selected (no space) that the spell checker would correct, never a link, e-mail address, path or password: three equal cells beside the mic, thin dividers, 44 pt tall, the ☰ hidden until the selection goes. Left « « mot » » (id `kbd.selection.keep`, VoiceOver « Garder mot ») hides the cells and changes nothing. Centre, the correction in bold (id `kbd.selection.correct`, « Corriger en … »). Right, the glyph and « Mémoriser » (id `kbd.selection.memorize`, « Mémoriser mot »), then « Mémorisé ✓ » in the accent for 1.5 s (id `kbd.selection.memorized`), a second tap undoes it, same inbox as the pill. The right cell is never truncated: the two others give way, and a long word or correction is cut in the middle. The cells fade in 0.15 s (with a slight scale unless Reduce Motion). Rules: `SelectionCorrection`, `ToolbarCentreSlot`.
- `vocabulary.keyboard-add.correct` (lot 1.0): the centre cell replaces the selected word with the correction in one tap, with a light haptic; for 2.5 s the slot then shows « ↺ « mot » » in the accent (id `kbd.selection.corrected`, « Corrigé en …. Touchez deux fois pour remettre … »), whose tap puts the original word back. The replacement is refused if the host's selection no longer is the word.
- `vocabulary.keyboard-add.keep` (lot 1.0): the left cell hides the strip; the host keeps the selection and the bar falls back to the suggestions.
- `vocabulary.term-alone` (lot 1.10, what an added term does): a term with no variant is no longer inert. Dictations rewrite its close spellings that are not dictionary words (`pivy` → `Pivi`, `ouisper` → `Ouispr`, never `pivot`, never `whisper`), the keyboard never autocorrects it and offers it as a completion, and a Smart Mode output naming it is not refused as ungrounded. The list row reads « Reconnu en dictée, protégé au clavier » (« Protégé au clavier » for a term under four letters, such as `AI`).

## How to get to it (user POV)

1. In any app, with the Ouispr keyboard up, double-tap a word to select it.
2. Tap « Mémoriser » in the bar (the pill, or the strip's right cell when a correction is proposed). It turns into « Mémorisé ✓ ».
3. Changed your mind within 1.5 s: tap « Mémorisé ✓ ». Later: Ouispr → Réglages → Vocabulaire, swipe the term away.
4. With the strip: tap the bold correction to replace the word (« ↺ « mot » » for 2.5 s puts it back), or « « mot » » to keep it.

## Driving it with axe + Argent

Measured 2026-11-29 (iOS 27.2, iPhone 17, « Ouispr Smoke », lot 1.0): in Rappels, type `maisno` on the Ouispr keys, double-tap it: the strip shows « « maisno » » | **maison** | Mémoriser. With the screen 402 pt wide its three cells sit at about x = 55, 163 and 270 pt, y = 567 pt; the keyboard's elements are not in `axe describe-ui`, so the cells are tapped by coordinates. The tap on « Mémorisé ✓ » or « ↺ » must follow within its window (1.5 s, 2.5 s): chain the taps in one command. A capitalised word (after a full stop or a line break) gets no correction, so the single pill shows instead. The older recipe below follows `typing.autocorrect`'s Rappels setup.

```bash
D=.claude/skills/verify-ouispr-ios/scripts/drive.sh
E=.claude/skills/verify-ouispr-ios/scripts/evidence.sh
$D full-access && $D select-keyboard
xcrun simctl launch <udid> com.apple.reminders
$D tap-label Rappel
$D wait-id inputView 10
$D type pivy && $D space
# Select the word: double-tap it in the field (coordinates from `argent run describe`).
axe tap -x <word-x> -y <word-y> --udid <udid> && axe tap -x <word-x> -y <word-y> --udid <udid>
$D wait-id kbd.vocabulary.add 5
$E kbd-vocabulary-add                    # → kbd.vocabulary-add
$D tap-id kbd.vocabulary.add
$D wait-id kbd.vocabulary.added 2
$E kbd-vocabulary-added                  # → kbd.vocabulary-added, within 1.5 s
ls "$GROUP_DIR/VocabularyInbox/Adds"     # one <uuid>.json holding {"term":"Pivy",…}
```

Then open Ouispr → Vocabulaire: the term is listed with « Reconnu en dictée, protégé au clavier », and `VocabularyInbox/Adds` is empty. For the undo, tap `kbd.vocabulary.added` before 1.5 s: `Adds` empties and `Undos` holds the id.

## Gotchas

- The pill needs Full Access (the inbox lives in the App Group) and the « Vocabulaire » switch on; the keyboard reads the switch and the vocabulary when it appears, so a change in the app shows on the next keyboard appearance.
- A secure field never shows it; the simulator cannot easily show a secure field hosting a third-party keyboard (see `dictation.keyboard`).
- The fuzzy recognition of a dictation needs a real transcript; drive it from `swift test` (`VocabularyFuzzyMatcherTests`), not the simulator.
- On a fresh device (the smoke test erases its own), the « Vocabulaire » switch is unset until OuisprApp seeds it after onboarding, and the pill stays hidden even with Pro forced: write it with `xcrun simctl spawn <udid> defaults write <group>/Library/Preferences/group.solutions.pivi.dictus.plist ouispr.vocabularyEnabled -bool YES`, then show the keyboard again.
- Reinstalling the app over itself drops the Ouispr keyboard back to the system one in the host: pick it again from the globe menu.
- A pending ↺ after an autocorrection (`typing.undo-correction`) outranks the selection for its few seconds; select once it has gone.
- Selection by double-tap depends on the host; Rappels and Notes report it to the keyboard through `selectionDidChange`.
