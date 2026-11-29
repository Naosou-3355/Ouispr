#!/bin/bash
# import-beta-history.sh — back up both Ouispr installs' dictations to the Mac, then hand
# the Beta's history and collection to the main app, which merges them at its next launch.
#
# Nothing on the iPhone is deleted or overwritten:
#   1. both App Group containers are copied to ~/Desktop/Ouispr-sauvegarde-<date>/
#      (main/ and beta/), whole;
#   2. the Beta's transcription_history.json and DictationSamples/ are copied into the
#      main app's container under Import/ (a folder that did not exist);
#   3. the main app, when next opened, merges them without changing or removing anything
#      it already has (OuisprCore PendingImport / HistoryMerge) and renames Import/ to
#      Import-done-<timestamp>. The Beta keeps its own copy.
#
# Usage: scripts/import-beta-history.sh [--backup-only] [DEVICE_UDID] [TEAM_ID]
#   DEVICE_UDID defaults to 00008160-001A08DA26A80036 (Alex's iPhone)
#   TEAM_ID     defaults to 2TAS4PL5SA (the team both installs were signed with)
# The iPhone must be plugged in and unlocked.
set -euo pipefail

BACKUP_ONLY=0
if [ "${1:-}" = "--backup-only" ]; then BACKUP_ONLY=1; shift; fi
DEVICE="${1:-00008160-001A08DA26A80036}"
TEAM="${2:-2TAS4PL5SA}"
MAIN_GROUP="group.solutions.pivi.dictus.$TEAM"
BETA_GROUP="group.solutions.pivi.ouisprbeta.$TEAM"
DEST="$HOME/Desktop/Ouispr-sauvegarde-$(date +%Y%m%d-%H%M%S)"

copy_from() { # group source local-destination
  xcrun devicectl device copy from --device "$DEVICE" \
    --domain-type appGroupDataContainer --domain-identifier "$1" \
    --source "$2" --destination "$3"
}

mkdir -p "$DEST/main" "$DEST/beta"
echo "1/3 Sauvegarde de l'app principale → $DEST/main"
copy_from "$MAIN_GROUP" "/" "$DEST/main"
echo "    Sauvegarde de la Beta → $DEST/beta"
copy_from "$BETA_GROUP" "/" "$DEST/beta"
ls -la "$DEST/main" "$DEST/beta"

if [ "$BACKUP_ONLY" = 1 ]; then echo "Sauvegarde faite, rien envoyé à l'iPhone."; exit 0; fi

HISTORY="$DEST/beta/transcription_history.json"
SAMPLES="$DEST/beta/DictationSamples"
[ -f "$HISTORY" ] || [ -d "$SAMPLES" ] || { echo "La Beta n'a ni historique ni collecte : rien à importer."; exit 0; }
if [ -f "$HISTORY" ]; then
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert isinstance(d,list); print(f"    historique Beta : {len(d)} dictées")' "$HISTORY"
fi

echo "2/3 Envoi dans Import/ de l'app principale"
if [ -f "$HISTORY" ]; then
  xcrun devicectl device copy to --device "$DEVICE" \
    --domain-type appGroupDataContainer --domain-identifier "$MAIN_GROUP" \
    --source "$HISTORY" --destination "Import/transcription_history.json"
fi
if [ -d "$SAMPLES" ]; then
  xcrun devicectl device copy to --device "$DEVICE" \
    --domain-type appGroupDataContainer --domain-identifier "$MAIN_GROUP" \
    --source "$SAMPLES" --destination "Import/DictationSamples"
fi
echo "3/3 Ouvrez Ouispr sur l'iPhone : la fusion se fait à l'ouverture."
