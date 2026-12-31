#!/bin/bash
# Screenshots on the iPhone Duo simulator, folded in different ways. Runs only in GitHub Actions (duo.yml).
# Usage: duo_shots.sh <app> <bundle id> <output folder> <list of screens> <name of the screen to fold live>
# Each line of the list: a picture name, then the launch arguments.
set -uo pipefail
APP="$1"; BUNDLE="$2"; OUT="$3"; LIST="$4"; LIVE="$5"
mkdir -p "$OUT"
xcrun simctl install "$HINGE_DEVICE" "$APP" || exit 1
xcrun simctl status_bar "$HINGE_DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 || true
# The app sees nine in the morning, to match the status bar. Etc/GMT counts the other way.
h=$(date -u +%H); n=$(( 9 - 10#$h )); [ "$n" -lt -12 ] && n=$(( n + 24 ))
if [ "$n" -ge 0 ]; then export SIMCTL_CHILD_TZ="Etc/GMT-$n"; else export SIMCTL_CHILD_TZ="Etc/GMT+$(( -n ))"; fi

failed=0
shoot() { # picture, launch arguments
  local out="$1"; shift
  xcrun simctl launch --terminate-running-process "$HINGE_DEVICE" "$BUNDLE" "$@" \
    -AppleLanguages "(en)" -AppleLocale en_US > /dev/null || { failed=$((failed+1)); return; }
  sleep 6
  hinge screenshot "$OUT/$out.png" || failed=$((failed+1))
}
lines() { sed 's/#.*//' "$LIST" | grep -v '^ *$'; }

for pose in closed open open-turned book; do
  case "$pose" in
    closed) angle=0; orient=portrait ;;
    open) angle=180; orient=portrait ;;
    open-turned) angle=180; orient=landscape-left ;;
    book) angle=110; orient=portrait ;;
  esac
  echo "== $pose"
  hinge "$angle" --wait || hinge "$angle" --wait || { echo "::warning::$pose: fold not confirmed"; failed=$((failed+1)); }
  hinge orient "$orient" || echo "::warning::$pose: orientation not confirmed"
  while read -r name args; do
    # shellcheck disable=SC2086
    shoot "$name-$pose" $args < /dev/null
  done < <(lines)
done
# Fold and unfold without restarting the app: what is open must stay open.
echo "== live fold"
hinge orient portrait || true
hinge open --wait || true
args=$(lines | awk -v n="$LIVE" '$1==n { $1=""; print; exit }')
# shellcheck disable=SC2086
shoot fold-1-open $args
hinge close --wait || true; sleep 3; hinge screenshot "$OUT/fold-2-closed.png" || true
hinge open --wait || true; sleep 3; hinge screenshot "$OUT/fold-3-open.png" || true
echo "failed: $failed"
[ "$(ls "$OUT"/*.png 2>/dev/null | wc -l)" -gt 0 ]
