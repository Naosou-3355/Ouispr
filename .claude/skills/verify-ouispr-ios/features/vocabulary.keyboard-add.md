# Add to vocabulary from the keyboard

- **ID:** `vocabulary.keyboard-add`
- **Tier:** Gratuit (the user's own list is free since the Pro offer of 25 Nov 2026; needs the « Vocabulaire » switch on and Full Access)
- **Targets:** OuisprKeyboard + OuisprCore + OuisprApp
- **Screens:** `kbd.vocabulary-add`, `kbd.vocabulary-added`, `app.pro.vocabulary` — see [screens.md](screens.md)

## Sub-features

- `vocabulary.keyboard-add.offer`: select a word (one to three words, 40 characters at most, with letters) in any app with the Ouispr keyboard: the toolbar's centre slot shows « Ajouter au vocabulaire + » (id `kbd.vocabulary.add`), left of the mic, ☰ kept. Never for a password field, text across lines, a link, an e-mail address or `@handle`, a number (`2026`, `12h30`), or a term already stored (ignoring case). Edge punctuation is dropped, case kept (`« Ouispr ».` → `Ouispr`). Rules: `VocabularySelectionCandidate`.
- `vocabulary.keyboard-add.added`: one tap stores the term — as a request in the App Group (`VocabularyInbox/Adds/<id>.json`), applied by OuisprApp when it next comes forward or opens Vocabulaire — and the pill reads « Ajouté ✓ » (id `kbd.vocabulary.added`) for 1.5 s, with a light haptic. The term works at once: the keyboard stops correcting it and offers it as a completion, and the next dictation recognises it, before the app has drained the request.
- `vocabulary.keyboard-add.undo`: a tap on « Ajouté ✓ » takes the add back (`VocabularyInbox/Undos/<id>.json`), and the pill offers the word again.
- `vocabulary.term-alone` (lot 1.10, what an added term does): a term with no variant is no longer inert. Dictations rewrite its close spellings that are not dictionary words (`pivy` → `Pivi`, `ouisper` → `Ouispr`, never `pivot`, never `whisper`), the keyboard never autocorrects it and offers it as a completion, and a Smart Mode output naming it is not refused as ungrounded. The list row reads « Reconnu en dictée, protégé au clavier » (« Protégé au clavier » for a term under four letters, such as `AI`).

## How to get to it (user POV)

1. In any app, with the Ouispr keyboard up, double-tap a word to select it.
2. Tap « Ajouter au vocabulaire + » in the bar. It turns into « Ajouté ✓ ».
3. Changed your mind within 1.5 s: tap « Ajouté ✓ ». Later: Ouispr → Réglages → Vocabulaire, swipe the term away.

## Driving it with axe + Argent

Not measured yet (TODO, main session): the recipe below follows `typing.autocorrect`'s Rappels setup.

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
- Selection by double-tap depends on the host; Rappels and Notes report it to the keyboard through `selectionDidChange`.
