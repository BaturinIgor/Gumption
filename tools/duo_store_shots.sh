#!/bin/bash
# App Store screenshots on the iPhone Duo simulator with captions from docs/appstore/<lang>.json:
# four on the inner display, then two on the outer one. Runs only in GitHub Actions, after hinge booted a Duo.
# Usage: duo_store_shots.sh <app> <output folder> [lang ...]   (default: all 20)
set -uo pipefail
APP="$1"; OUT="$2"; shift 2
LANGS=("$@")
[ ${#LANGS[@]} -eq 0 ] && LANGS=(en de fr es it pt-BR nl sv da nb fi pl cs tr ja ko zh-Hans zh-Hant ru uk)
BUNDLE=app.gumption.Gumption
mkdir -p build/raw
swiftc -O tools/screenshots/compose.swift -o build/compose || exit 1
swiftc -O tools/screenshots/check.swift -o build/check || exit 1
xcrun simctl install "$HINGE_DEVICE" "$APP" || exit 1
xcrun simctl status_bar "$HINGE_DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 || true

locale_for() {
  case "$1" in
    en) echo en_US ;; pt-BR) echo pt_BR ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;; nb) echo nb_NO ;;
    ja) echo ja_JP ;; ko) echo ko_KR ;; sv) echo sv_SE ;; da) echo da_DK ;; cs) echo cs_CZ ;; uk) echo uk_UA ;;
    *) echo "${1}_$(echo "$1" | tr '[:lower:]' '[:upper:]')" ;;
  esac
}
caption() { # language, scene, title or subtitle
  python3 -c "import json,sys;print(next(s[sys.argv[3]] for s in json.load(open('docs/appstore/'+sys.argv[1]+'.json'))['screenshots'] if s['scene']==sys.argv[2]))" "$@"
}
take() { # canvas, then number-scene pairs
  local canvas="$1"; shift
  for lang in "${LANGS[@]}"; do
    mkdir -p "$OUT/$lang"
    for item in "$@"; do
      local n="${item%%-*}" scene="${item#*-}" ok="" theme=indigo
      local raw="build/raw/$lang-$canvas-$scene.png"
      case "$scene" in focus|stuck) theme=night ;; home) theme=warm ;; esac
      for try in 1 2 3; do
        xcrun simctl launch --terminate-running-process "$HINGE_DEVICE" "$BUNDLE" -Screenshots "$scene" \
          -AppleLanguages "($lang)" -AppleLocale "$(locale_for "$lang")" > /dev/null < /dev/null || exit 1
        sleep $((4 + try * 2))
        hinge screenshot "$raw" < /dev/null > /dev/null || exit 1
        build/check "$raw" "$scene" && { ok=1; break; }
        echo "  retry $lang $scene ($try)"
      done
      [ -n "$ok" ] || { echo "::error::$lang $scene does not look right"; exit 1; }
      build/compose "$raw" "$OUT/$lang/$n-$scene.png" "$(caption "$lang" "$scene" title)" \
        "$(caption "$lang" "$scene" subtitle)" "$theme" "$canvas" || exit 1
    done
    echo "$lang: $(ls "$OUT/$lang" | wc -l)"
  done
}
hinge orient portrait || true
hinge open --wait || hinge open --wait || exit 1
take duo-inner 1-focus 2-detail 3-stuck 4-week
hinge close --wait || hinge close --wait || exit 1
take duo-outer 5-focus 6-home
