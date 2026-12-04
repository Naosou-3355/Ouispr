#!/bin/bash
# keyboard-geometry-check.sh — headless check of the Ouispr keyboard's top band geometry.
#
# The band above the keys (its height, where the ☰ and the mic sit) has regressed four
# times. This script measures it from simulator screenshots, in four scenarios, and
# compares it with the reference values below:
#
#   safari-first     Safari's address field, the first time the keyboard opens there
#   safari-switch    the same field after switching to Apple's keyboard and back
#   messages-first   Messages' text field, first opening
#   messages-switch  the same field after switching to Apple's keyboard and back
#
# It ends with `GEOMETRY PASS` or `GEOMETRY FAIL <check>`, and exits 0 or 1 accordingly.
# See docs/agents/keyboard-geometry-check.md.
#
# Setup (device, build, install, onboarding screens, Full Access) is the smoke test's own
# steps 1-6, reused rather than copied: the script derives a setup script from
# scripts/simulator-smoke-test.sh at run time, with three exact edits (Ouispr first in
# the keyboard list so its first opening involves no switch, the repository path, and
# the scenarios instead of the smoke test's step 7 tail). An edit that no longer matches
# stops the run with `GEOMETRY FAIL setup`, so a change to the smoke test cannot silently
# change what this check does.
#
# Usage:
#   scripts/keyboard-geometry-check.sh
#
# Environment (all optional):
#   OUISPR_GEOMETRY_OUT      artifact root, default $TMPDIR/ouispr-geometry (refused inside the repo)
#   OUISPR_GEOMETRY_RUNTIME  default com.apple.CoreSimulator.SimRuntime.iOS-27-2, the
#                            runtime the reference values were measured on
#
# Requires: what the smoke test requires (Xcode 26.4.1 or newer, axe, python3), and sips.
set -euo pipefail

# --- Reference values ---------------------------------------------------------------
# Those of build 1.4 (85), commit dd0a392 (band contents centred when the strip is
# there), measured on 2026-12-04 on an iPhone 17 (402 x 874 pt), iOS 27.2, dark
# appearance. A deliberate change to the band updates them here, in one place, with the
# build and date it was measured on.

# Glass top -> top of the key row, in points: without the system strip iOS sometimes
# draws above third-party keyboards, and with it (17 pt more).
export GEO_BAND_NO_STRIP=52.3
export GEO_BAND_STRIP=69.3
export GEO_BAND_TOL=1.5
# Whether each scenario must show the strip: Safari's first opening has none, Messages
# always has it. After a switch in Safari iOS adds it (measured), but that is iOS's
# choice, not ours, so either is accepted there.
export GEO_EXPECT_STRIP="safari-first:no safari-switch:any messages-first:yes messages-switch:any"
# Our own view never moves relative to the keys: bottom of the ☰ and mic ink to the top
# of the key row, in points.
export GEO_MENU_BELOW=27.0
export GEO_MIC_BELOW=25.0
export GEO_VIEW_TOL=1.0
# Where the glyphs' centre sits in the band, 0 at the glass top, 1 at the keys. With the
# strip it must be halfway (Alex, 4 Dec 2026: « équidistance », constant). Without it
# (Safari's first opening) the keyboard cannot tell the strip is missing (probe of
# 4 Dec 2026: window, screen, superview chain, layout guide, safe areas all identical),
# so the glyphs sit 8.5 pt above the middle: 0.338 measured, recorded, not a goal.
export GEO_RATIO_STRIP=0.50
export GEO_RATIO_NO_STRIP=0.338
export GEO_RATIO_TOL=0.03
# ☰ centred over the A|Z gap, mic over the O|P gap (Alex, 4 Dec 2026), in points.
export GEO_GAP_TOL=1.0
# A switch may add the 17 pt strip, never more (the band once doubled).
export GEO_SWITCH_GROWTH_MAX=17.0
export GEO_SCENARIOS="safari-first safari-switch messages-first messages-switch"

# ------------------------------------------------------------------------------------

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SELF="$REPO_ROOT/scripts/keyboard-geometry-check.sh"
MEASURE="$REPO_ROOT/scripts/keyboard-geometry/measure.py"

# --- Scenarios: run inside the derived setup script, device booted, Ouispr ready ------

drive() {
  local udid=$1 group_dir=$2 out=$3
  local log_file="$group_dir/ouispr_debug.log"

  frame_of() { # <AXUniqueId|AXLabel|AXLabel-contains> <value>: "x y w h" of the first match
    axe describe-ui --udid "$udid" 2>/dev/null | python3 -c '
import json, sys
kind, value = sys.argv[1], sys.argv[2]
def hit(n):
    if kind == "id": return n.get("AXUniqueId") == value
    if kind == "label": return n.get("AXLabel") == value
    return value in (n.get("AXLabel") or "")
def walk(n):
    if hit(n):
        f = n["frame"]; print(f["x"], f["y"], f["width"], f["height"]); sys.exit(0)
    for c in n.get("children") or []: walk(c)
for root in json.load(sys.stdin): walk(root)
sys.exit(1)
' "$1" "$2"
  }
  wait_frame() { # <kind> <value> [timeout]
    local waited=0 f
    while [ "$waited" -lt "${3:-15}" ]; do
      if f=$(frame_of "$1" "$2"); then echo "$f"; return 0; fi
      sleep 1; waited=$((waited + 1))
    done
    return 1
  }
  tap_centre() { # <kind> <value>
    local f x y w h
    f=$(wait_frame "$1" "$2") || { echo "no element $1 '$2' on screen"; return 1; }
    read -r x y w h <<<"$f"
    axe tap -x "$(python3 -c "print(round($x + $w / 2))")" -y "$(python3 -c "print(round($y + $h / 2))")" \
      --udid "$udid" >/dev/null
  }
  long_press() { # <x> <y>: one HID session, or the globe cycles past third-party keyboards
    axe batch --udid "$udid" --step "touch -x $1 -y $2 --down" --step "sleep 1.8" \
      --step "touch -x $1 -y $2 --up" >/dev/null
  }
  dismiss_splashes() { # first-run "Continuer"/"Continue" sheets of Safari and Apple's keyboard
    local _
    for _ in 1 2 3; do
      if frame_of label Continuer >/dev/null; then tap_centre label Continuer; sleep 1.5
      elif frame_of label Continue >/dev/null; then tap_centre label Continue; sleep 1.5
      else return 0; fi
    done
  }
  shot() { # <scenario>: let the keyboard settle, capture, measure
    sleep 3
    xcrun simctl io "$udid" screenshot "$out/$1.png" >/dev/null 2>&1
    python3 "$MEASURE" measure "$out/$1.png" "$SCREEN_W" "$SCREEN_H" >"$out/$1.json"
  }
  switch_and_back() {
    # Ouispr's globe is drawn by the keyboard, outside the accessibility tree: bottom-left,
    # 41 pt from the left and bottom edges (iPhone 17).
    long_press 41 "$(python3 -c "print(round($SCREEN_H - 41))")"
    sleep 1
    tap_centre label-contains "AZERTY" || return 1
    sleep 2
    dismiss_splashes
    local f x y w h
    f=$(wait_frame label "Clavier suivant") || { echo "Apple's keyboard did not come up"; return 1; }
    read -r x y w h <<<"$f"
    long_press "$(python3 -c "print(round($x + $w / 2))")" "$(python3 -c "print(round($y + $h / 2))")"
    sleep 1
    tap_centre label "Ouispr, multilingue" || return 1
  }

  local root
  root=$(axe describe-ui --udid "$udid" 2>/dev/null | python3 -c '
import json, sys
f = json.load(sys.stdin)[0]["frame"]; print(f["width"], f["height"])') || { echo "no accessibility tree"; return 1; }
  read -r SCREEN_W SCREEN_H <<<"$root"
  xcrun simctl ui "$udid" appearance dark

  echo "[$(date +%H:%M:%S)] scenario safari-first"
  xcrun simctl launch "$udid" com.apple.mobilesafari >/dev/null
  tap_centre id TabBarItemTitle || return 1
  dismiss_splashes
  # Ouispr is first in the keyboard list: its first opening needs no switch.
  local waited=0
  until grep -q '<KBD> .*fullAccess=true' "$log_file" 2>/dev/null; do
    [ "$waited" -lt 15 ] || { echo "the Ouispr keyboard never logged fullAccess=true"; return 1; }
    sleep 1; waited=$((waited + 1))
  done
  shot safari-first

  echo "[$(date +%H:%M:%S)] scenario safari-switch"
  switch_and_back || return 1
  shot safari-switch

  echo "[$(date +%H:%M:%S)] scenario messages-first"
  xcrun simctl openurl "$udid" "sms:5555648583"
  tap_centre id messageBodyField || return 1
  dismiss_splashes
  shot messages-first

  echo "[$(date +%H:%M:%S)] scenario messages-switch"
  switch_and_back || return 1
  shot messages-switch

  python3 "$MEASURE" check "$out"
}

if [ "${1:-}" = "--drive" ]; then
  # Called by the derived setup script, whose exit trap then uninstalls Ouispr and shuts
  # the device down. Prints the table and writes $3/verdict.
  set +e
  drive "$2" "$3" "$4" | tee "$4/drive.out"
  set -e
  if [ ! -f "$4/verdict" ]; then
    echo "FAIL scenarios: $(tail -n 1 "$4/drive.out")" >"$4/verdict"
  fi
  exit 0
fi

# --- Main ---------------------------------------------------------------------------

cd "$REPO_ROOT"
COMMIT=$(git rev-parse --short HEAD)
if [ -n "$(git status --porcelain)" ]; then COMMIT="$COMMIT-dirty"; fi
OUT_ROOT="${OUISPR_GEOMETRY_OUT:-${TMPDIR:-/tmp}/ouispr-geometry}"
mkdir -p "$OUT_ROOT"
OUT_ROOT=$(cd "$OUT_ROOT" && pwd -P)
case "$OUT_ROOT/" in
  "$(pwd -P)/"*) echo "error: OUISPR_GEOMETRY_OUT ($OUT_ROOT) is inside the repository." >&2; exit 2 ;;
esac
RUN_DIR="$OUT_ROOT/$(date +%Y%m%d-%H%M%S)-$COMMIT"
mkdir -p "$RUN_DIR/shots"
START=$(date +%s)
echo "Ouispr keyboard geometry check — commit $COMMIT"
echo "artifacts: $RUN_DIR"

finish() {
  local verdict
  verdict=$(cat "$RUN_DIR/shots/verdict" 2>/dev/null || echo "FAIL setup: see $RUN_DIR/setup.log")
  echo "run time: $(( $(date +%s) - START )) s"
  if [ "$verdict" = PASS ]; then
    echo "GEOMETRY PASS commit=$COMMIT"
    exit 0
  fi
  echo "GEOMETRY $verdict"
  exit 1
}

# Derive the setup script from the smoke test. Each edit must match exactly once.
python3 - "$REPO_ROOT" "$RUN_DIR/setup.sh" <<'PY' || { echo "smoke test no longer matches the geometry check's edits" >"$RUN_DIR/setup.log"; finish; }
import sys
root, dest = sys.argv[1], sys.argv[2]
text = open(f"{root}/scripts/simulator-smoke-test.sh").read()

def edit(old, new):
    global text
    if text.count(old) != 1:
        sys.exit(f"edit not found exactly once: {old[:60]!r}")
    text = text.replace(old, new)

edit('REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)', f'REPO_ROOT="{root}"')
edit('''prefs["AppleKeyboards"] = [
    "fr_FR@sw=AZERTY-French;hw=Automatic",
    "en_US@sw=QWERTY;hw=Automatic",
    "emoji@sw=Emoji",
    keyboard,
]''', '''prefs["AppleKeyboards"] = [
    keyboard,
    "fr_FR@sw=AZERTY-French;hw=Automatic",
    "en_US@sw=QWERTY;hw=Automatic",
    "emoji@sw=Emoji",
]''')
start = text.index('xcrun simctl launch "$UDID" com.apple.mobilesafari >/dev/null || fail "could not open Safari"')
if text.count('xcrun simctl launch "$UDID" com.apple.mobilesafari') != 1:
    sys.exit("Safari launch line not unique")
text = text[:start] + '''# --- Geometry scenarios (keyboard-geometry-check.sh) --------------------------
step "7 geometry scenarios"
set +e
"$GEOMETRY_SELF" --drive "$UDID" "$GROUP_DIR" "$GEOMETRY_SHOTS" 2>"$GEOMETRY_SHOTS/drive.err"
set -e
exit 0
'''
text = text.replace("SMOKE FAIL step", "GEOMETRY SETUP FAIL step")
open(dest, "w").write(text)
PY
chmod +x "$RUN_DIR/setup.sh"

set +e
GEOMETRY_SELF="$SELF" GEOMETRY_SHOTS="$RUN_DIR/shots" \
  OUISPR_SMOKE_DEVICE_NAME="Ouispr Smoke Geometry" \
  OUISPR_SMOKE_RUNTIME="${OUISPR_GEOMETRY_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-2}" \
  OUISPR_SMOKE_OUT="$RUN_DIR/setup" \
  "$RUN_DIR/setup.sh" >"$RUN_DIR/setup.log" 2>&1
set -e
# The table the scenarios printed, then the setup's own failure line if there was one.
cat "$RUN_DIR/shots/table.txt" 2>/dev/null || true
grep -E 'GEOMETRY SETUP FAIL' "$RUN_DIR/setup.log" | tail -n 1 || true
finish
