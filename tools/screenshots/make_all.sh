#!/bin/bash
# Builds App Store screenshots for every language: shoots each scene in the simulator in that
# language, then composes it with the caption from docs/appstore/<lang>.json.
# Output: docs/appstore/screenshots/<lang>/<n>-<scene>.png (1320x2868, the 6.9" size).
# Usage: tools/screenshots/make_all.sh [lang ...]   (default: all 20)
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE="${DEVICE:-iPhone 18 Pro Max}"
LANGS=("$@")
[ ${#LANGS[@]} -eq 0 ] && LANGS=(en de fr es it pt-BR nl sv da nb fi pl cs tr ja ko zh-Hans zh-Hant ru uk)

swiftc -O tools/screenshots/compose.swift -o build/compose 2>/dev/null
swiftc -O tools/screenshots/check.swift -o build/check 2>/dev/null
xcrun simctl boot "$DEVICE" 2>/dev/null || true
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl status_bar "$DEVICE" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --operatorName "" --batteryState charged --batteryLevel 100
xcrun simctl install "$DEVICE" build/dd/Build/Products/Debug-iphonesimulator/Gumption.app

theme() {
  case "$1" in
    focus|stuck) echo night ;;
    home) echo warm ;;
    *) echo indigo ;;
  esac
}

locale_for() {
  case "$1" in
    en) echo en_US ;; pt-BR) echo pt_BR ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;; nb) echo nb_NO ;;
    ja) echo ja_JP ;; ko) echo ko_KR ;; sv) echo sv_SE ;; da) echo da_DK ;; cs) echo cs_CZ ;; uk) echo uk_UA ;;
    *) echo "${1}_$(echo "$1" | tr '[:lower:]' '[:upper:]')" ;;
  esac
}

for LANG_CODE in "${LANGS[@]}"; do
  META="docs/appstore/$LANG_CODE.json"
  OUT="docs/appstore/screenshots/$LANG_CODE"
  mkdir -p "$OUT" build/raw
  # Warm-up launch: the first launch in a new language is slow and would miss the scene.
  SHOOT_WAIT=8 tools/shoot.sh home "$LANG_CODE" build/raw/warmup.png "$DEVICE" "$(locale_for "$LANG_CODE")"
  COUNT=$(python3 -c "import json;print(len(json.load(open('$META'))['screenshots']))")
  for ((i = 0; i < COUNT; i++)); do
    read -r SCENE < <(python3 -c "import json;print(json.load(open('$META'))['screenshots'][$i]['scene'])")
    TITLE=$(python3 -c "import json;print(json.load(open('$META'))['screenshots'][$i]['title'])")
    SUB=$(python3 -c "import json;print(json.load(open('$META'))['screenshots'][$i]['subtitle'])")
    RAW="build/raw/$LANG_CODE-$SCENE.png"
    for attempt in 1 2 3; do
      SHOOT_WAIT=$(( ${SHOOT_WAIT:-7} + attempt * 2 )) tools/shoot.sh "$SCENE" "$LANG_CODE" "$RAW" "$DEVICE" "$(locale_for "$LANG_CODE")"
      if build/check "$RAW" "$SCENE" >/dev/null; then break; fi
      echo "  retry $LANG_CODE $SCENE ($attempt)"
      [ "$attempt" = 3 ] && echo "  FAILED $LANG_CODE $SCENE"
    done
    build/compose "$RAW" "$OUT/$((i + 1))-$SCENE.png" "$TITLE" "$SUB" "$(theme "$SCENE")"
  done
  echo "$LANG_CODE: $COUNT screenshots"
done
