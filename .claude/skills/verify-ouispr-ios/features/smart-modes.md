# Smart Modes

- **ID:** `smart-modes`
- **Tier:** Pro
- **Targets:** OuisprKeyboard + OuisprApp + OuisprCore
- **Screens:** `kbd.smart-mode-fan`, `app.pro.smart-modes`, `app.onboarding.smart-modes-scene`, `app.onboarding.smart-mode-pick` — see [screens.md](screens.md)

## Sub-features

- `smart-modes.fan`: Hold the mic, drag up, release on a mode: the dictation is rewritten in it; « Normal » clears it. Since lot 1.4 the fan is a plain list in one glass panel, titled « Mode de la prochaine dictée » in the bar: ink icon (text.alignleft, pencil.line, list.bullet, globe), name, one-line sub-text, a tick on the current mode, a neutral highlight under the finger. « Aucun » reads « Normal » everywhere.
- `smart-modes.structured`: Rédigé (formerly Structuré; identifier unchanged): a long dictation put in order.
- `smart-modes.list`: Liste: ideas as bullet points.
- `smart-modes.message`: Message: a clear message, ready to send.
- `smart-modes.summary`: Résumé: the gist in a few sentences.
- `smart-modes.translate`: Traduction → FR / EN / ES / DE.
- `smart-modes.pin`: Choose up to three modes shown in the keyboard (add, remove, reorder).
- `smart-modes.toggle`: « Mode intelligent » on/off switch.
- `smart-modes.home-menu`: In the app, the mode's name under Home's character is the button (lot 1.13, 29 Nov 2026: no background, no glyph, no « Mode »: the name alone, « Normal ⌄ », in bold ink at 50 % — full ink under Increase Contrast — with a thin chevron; `home.mode`, 44 pt; VoiceOver « Mode de dictée, Normal »). It opens iOS's own menu, with no title: Normal, the pinned modes under their app names (Rédigé, Liste, Traduire → EN; the keyboard fan keeps « → EN »), each with two or three words under it (« Nettoyé, sans plus », « Prêt à envoyer », « Points clés », « Court et direct », « L'essentiel », « En anglais ») and no glyph, the Pro row for a non-subscriber, the reason modes cannot run as the first row, then one submenu: « Mode par défaut » (only where there is a choice). The transcription style is no longer in this menu: it is set in Réglages → « Style de retranscription » only. The tick marks the mode the next dictation runs. A tap arms a mode for the next dictation only; after it the mode returns to the default. The default is no longer a long press on a row (a system menu has none): it is the submenu, or Réglages → « Mode par défaut » (footer « Mode utilisé au début de chaque dictée. »). Where modes are not offered the line reads « Touchez le micro et parlez. ». What's new's first page (`app.whats-new`) draws this name and its menu.

## How to get to it (user POV)

1. With Pro, open the Ouispr keyboard in any app.
2. Hold the mic, slide up to a mode (e.g. Liste), let go, speak.
3. Choose which three modes appear: Ouispr → Réglages → Ouispr Pro → Mode intelligent.

## Driving it with axe + Argent

```bash
.claude/skills/verify-ouispr-ios/scripts/launch.sh --skip-onboarding
.claude/skills/verify-ouispr-ios/scripts/drive.sh set-default ouispr.debugProEntitlementForced -bool YES
.claude/skills/verify-ouispr-ios/scripts/drive.sh tab Réglages
.claude/skills/verify-ouispr-ios/scripts/drive.sh tap-label "Ouispr Pro, Pro actif"
.claude/skills/verify-ouispr-ios/scripts/drive.sh tap-label "Mode intelligent, Reformulez vos textes avec une IA embarquée, Activé"
.claude/skills/verify-ouispr-ios/scripts/drive.sh tap-label "Ajouter Message au clavier"          # pin a mode
.claude/skills/verify-ouispr-ios/scripts/drive.sh full-access && .claude/skills/verify-ouispr-ios/scripts/drive.sh select-keyboard
(.claude/skills/verify-ouispr-ios/scripts/drive.sh kbd mic-fan &) ; sleep 2.6
.claude/skills/verify-ouispr-ios/scripts/evidence.sh fan        # screenshot DURING the drag
.claude/skills/verify-ouispr-ios/scripts/drive.sh wait-log 'smartModeFanAborted' 10
```

## Gotchas

- **Not drivable in the simulator:** a Smart Mode rewrite. Apple Intelligence is unavailable, so the fan opens with every mode greyed out and « Les modes exigent Apple Intelligence. Activez-le dans Réglages. »
- Pro is reached through the trial (end of onboarding) or the Debug-only `ouispr.debugProEntitlementForced` key (Settings → Developer → Force Pro entitlement).
- `kbd mic-fan` releases on nothing (`smartModeFanAborted`), so nothing records. Releasing on a mode would start a recording.
- Screenshot during the drag: after release the fan is gone.
