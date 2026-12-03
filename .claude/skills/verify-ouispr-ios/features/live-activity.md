# Live Activity and Dynamic Island

- **ID:** `live-activity`
- **Tier:** Gratuit (Free)
- **Targets:** OuisprWidgets + OuisprApp
- **Screens:** `widget.live-activity` (not captured) — see [screens.md](screens.md)

## Sub-features

- `live-activity.standby`: The ink character's two eyes in the Dynamic Island while Ouispr is ready (« Prêt » expanded); two dots when a call pauses it (« En pause »).
- `live-activity.states`: Since lot 1.12, the character in its pose per phase: the wave following the voice and the elapsed time while recording (« J'écoute »), a crest while transcribing (« Je transcris… ») and while the Smart mode writes (« Je rédige… »), laughing eyes when done (« C'est écrit », the text below), muted eyes and « Échec » on a failure. The minimal view shows the eyes, never the wave. A phase change morphs the stroke in 0.6 s.
- `live-activity.stop-standby`: Stop Ouispr between dictations from the island (power button, in ink).
- `live-activity.controls`: Dictate (the logo's bars on an ink disc) and stop (a square on an ink disc) in the expanded island and on the Lock Screen.
- `live-activity.toggle`: « Live Activity » switch in Réglages → Clavier.
- `live-activity.inactivity-timeout`: « Délai d’inactivité » picker in Réglages → Clavier (Immédiatement / 1 min / 5 min / 10 min default / 30 min / 1 h / Illimité): how long the engine and the standby pill stay after a dictation (#380).

## How to get to it (user POV)

1. Open Ouispr once: the orange « On » pill appears in the Dynamic Island.
2. Long-press the island to stop Ouispr between dictations.

## Driving it with axe + Argent

```bash
.claude/skills/verify-ouispr-ios/scripts/launch.sh --skip-onboarding
axe button home --udid <udid>
.claude/skills/verify-ouispr-ios/scripts/evidence.sh island
```

## Holding a phase (DEBUG builds)

`LiveActivityDemo` (OuisprApp, DEBUG only) holds the activity in named phases, so each presentation can be captured without a model or a voice:

```bash
SIMCTL_CHILD_OUISPR_LA_DEMO="recording:600" xcrun simctl launch <udid> com.pivi.dictus
# wait ~7 s for the request, then:
axe button home --udid <udid>                                   # compact
axe touch -x 201 -y 27 --down --up --delay 1.2 --udid <udid>    # expanded (iPhone 17 Pro)
axe button lock --udid <udid>                                   # Lock Screen
```

Phases: `standby`, `paused`, `recording`, `transcribing`, `processing`, `ready`, `failed`, comma-separated as `phase:seconds` to play a sequence. It turns the app's Live Activity preference off on that device. Capture with `axe screenshot`: `simctl io screenshot` leaves the island out. The first activity asks « Autoriser les activités en direct ? » on the Lock Screen, then « Toujours autoriser » once more.

## Gotchas

- Not reproduced in this skill's runs: with no model installed and the device slimmed, the Home screen showed no island after leaving Ouispr. CLAUDE.md notes (unmeasured) that a Live Activity test needs `simslim on <udid> --except widgets`; `launch.sh` does not pass it.
- A dev install kills running Live Activities; Focus modes drop their alerts. Device only.
