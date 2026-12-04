# Keyboard geometry check

One command that measures, headlessly on the maintainer's Mac, the band above the Ouispr keyboard's keys, and compares it with the reference values: how tall the band is, and where the ☰ and the mic sit. This area regressed four times (#166 among them), each time noticed on the iPhone.

```bash
scripts/keyboard-geometry-check.sh
```

It takes about three minutes (165 to 204 s measured on 2026-12-04), prints one table, and ends with exactly one of:

```
GEOMETRY PASS commit=<sha>
GEOMETRY FAIL <scenario>: <what was measured and what was expected>
```

The exit code matches: 0 on a pass, 1 otherwise.

## When to run it

Run it before opening a PR for any change to:

- `OuisprKeyboard/Views/ToolbarView.swift`: the bar's height, the side inset, the vertical centring, the end controls;
- the keyboard's height in `KeyboardViewController`;
- the key grid (`KeyboardView`, its row insets and margins);
- the ☰ or mic glyphs (`InkBarsMicButton`, the menu glyph).

Paste the result line and the table into the PR. A pass is not a device validation: the iPhone draws the system glass differently from the simulator (see "Limits").

## The four scenarios

| Scenario | What it is |
| --- | --- |
| `safari-first` | Safari's address field, the first time the keyboard opens there |
| `safari-switch` | the same field after switching to Apple's keyboard and back to Ouispr |
| `messages-first` | Messages' text field, first opening |
| `messages-switch` | the same field after a switch to Apple's keyboard and back |

Ouispr is written **first** in the device's keyboard list, so its first opening in Safari involves no switch. That first opening is where iOS draws no system strip above the keyboard. After any switch, iOS adds a 17 pt strip.

## What is measured

Every value comes from the screenshot pixels (dark appearance), not from the code, so it measures what is drawn. `scripts/keyboard-geometry/measure.py` does the measuring, with the standard library only: `sips` turns each PNG into a BMP.

- **Band**: from the top edge of the system glass to the top of the key row.
- **Strip**: `no` when the band matches the no-strip reference, `yes` when it matches the strip reference.
- **Ratio**: where the glyphs' centre sits in the band, from 0 at the glass top to 1 at the keys.
- **☰−A|Z, mic−O|P**: the horizontal offset of each glyph's ink centre from the gap between the first two keys and the last two keys.
- **Above / below**: the empty space between the glyph ink and the glass top, and between the glyph ink and the keys.
- **Height**: the keyboard's total height, from the glass top to the bottom of the screen.

## What is checked

The checks run against the reference values at the top of `scripts/keyboard-geometry-check.sh`, which are those of build 1.4 (85) on an iPhone 17 running iOS 27.2:

| Check | Reference |
| --- | --- |
| Band, no strip / with strip | 52.3 / 69.3 pt, ±1.5 (anything else fails) |
| Strip expected | none at `safari-first`, present at `messages-first`; either after a switch (that one is iOS's choice) |
| ☰ over A\|Z, mic over O\|P | within 1 pt |
| Glyph centre in the band, with strip | 0.50 (halfway between glass top and keys), ±0.03 |
| Glyph centre in the band, no strip (Safari's first opening) | 0.338, ±0.03: recorded, the keyboard cannot tell the strip is missing |
| Our view never moves: ink bottom → keys | ☰ 27.0 pt, mic 25.0 pt, ±1 |
| Growth after a switch | at most 17 pt (+1.5): the strip, never a doubled band |

A deliberate change to the band updates these values in that one place, with the build and the date of the new measurement.

## How it runs

The setup is the smoke test's steps 1 to 6, reused rather than copied: device, build, install, onboarding screens, Full Access. At run time the script derives a setup script from `scripts/simulator-smoke-test.sh` and makes three exact edits to it:

1. Ouispr goes first in the keyboard list.
2. The repository path is set.
3. The smoke test's Safari and mic tail is replaced by the four scenarios.

If one of those edits no longer matches, the run stops with `GEOMETRY FAIL setup` rather than checking something else.

It uses its own device, `Ouispr Smoke Geometry` (iPhone 17, iOS 27.2; `OUISPR_GEOMETRY_RUNTIME` overrides the runtime). The device is created on the first run, **erased on every run**, kept between runs, and shut down at the end with Ouispr uninstalled. Like `Ouispr Smoke`, it is permanent. Slim it once after its creation (`simslim on <udid> --keep com.apple.remindd`, CLAUDE.md) when simslim is installed. The run never brings a simulator window to the front.

## Artifacts

They go under `$OUISPR_GEOMETRY_OUT` (default `$TMPDIR/ouispr-geometry`), in `<date>-<time>-<sha>`:

- `shots/<scenario>.png`, `.json`: each screenshot and its measurements;
- `shots/table.txt`, `shots/verdict`: the result;
- `setup.log`, `setup/…`: the derived setup's output and the smoke test's own artifacts (build log, screenshots);
- `setup.sh`: the derived setup script that was run.

## Limits

- The reference values belong to one device and one runtime. Another device size or runtime moves the glass and the keys. Measure again and say so before comparing.
- The simulator's glass is not the iPhone's in every state: on the device, Alex measured different distances without the strip (3 Dec 2026). The check catches regressions in **our** layout (bar height, insets, centring) and a band that doubles. It does not prove the iPhone looks right.
- It reads French system labels (`Continuer`, `Clavier suivant`, the AZERTY keyboard, `Ouispr, multilingue`), as the smoke test does.
