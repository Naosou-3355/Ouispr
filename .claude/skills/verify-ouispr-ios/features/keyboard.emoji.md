# Emoji

- **ID:** `keyboard.emoji`
- **Tier:** Gratuit (Free)
- **Targets:** OuisprKeyboard
- **Screens:** `kbd.emoji` — see [screens.md](screens.md)

## Sub-features

- `emoji.picker`: Apple's layout (1.3): the search field on top (the toolbar is hidden), one grid scrolling sideways through every section, square cells in 8 columns, the bar's line icons with a round grey disc on the current section, a tap on an icon jumps to its section.
- `emoji.skin-tones`: a long press on an emoji that takes a tone opens the six variants above it; the choice is inserted and remembered for that emoji.
- `emoji.recents`: « Fréquemment utilisés », ranked by use (frequency and recency), first in the grid.
- `emoji.search`: « Rechercher un Emoji » field on top, with French keywords.
- `emoji.suggestion`: typing a keyword (≥ 3 letters, French) offers its emoji in the suggestion bar's last slot (« pizza » → 🍕).
- `emoji.back-to-letters`: ABC returns to the letters.
- `emoji.closed-on-reappearance` (#505): the picker does not survive the keyboard going away. Left open, then the keyboard dismissed (same app) or another app's field focused, the keyboard comes back on the letters, like Apple's. Check: open the picker, dismiss the keyboard, focus the field again → letters; the App Group log's `viewWillAppear_afterHandle` line reads `mode=keys`.

## How to get to it (user POV)

1. In the Ouispr keyboard, tap 😀 next to 123.
2. Pick an emoji; tap ABC to return to the letters.

## Driving it with axe + Argent

```bash
.claude/skills/verify-ouispr-ios/scripts/drive.sh full-access && .claude/skills/verify-ouispr-ios/scripts/drive.sh select-keyboard
.claude/skills/verify-ouispr-ios/scripts/drive.sh kbd emoji
.claude/skills/verify-ouispr-ios/scripts/evidence.sh emoji
.claude/skills/verify-ouispr-ios/scripts/drive.sh kbd abc
```

## Gotchas

- Emoji cells are inside the keyboard: coordinates only. A touch on fully transparent pixels never reaches a keyboard extension: the grid and the bar carry a near-invisible fill, keep it.
- Browsing every section costs memory (each emoji drawn once keeps a CoreText image, ~48 KB): measure `footprint` end to end after any change to the grid. Recents persist in the App Group across runs on the same device, never across devices (each run's device is new).
