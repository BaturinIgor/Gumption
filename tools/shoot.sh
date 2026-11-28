#!/bin/bash
# Captures one app screen in the simulator in screenshot mode.
# Usage: tools/shoot.sh <scene> <lang> <out.png> [device] [locale]
set -euo pipefail
SCENE="$1"; LANG_CODE="$2"; OUT="$3"; DEVICE="${4:-iPhone 18 Pro}"; LOCALE="${5:-$LANG_CODE}"
BUNDLE=app.gumption.Gumption
xcrun simctl terminate "$DEVICE" "$BUNDLE" >/dev/null 2>&1 || true
xcrun simctl launch "$DEVICE" "$BUNDLE" -Screenshots "$SCENE" -AppleLanguages "($LANG_CODE)" -AppleLocale "$LOCALE" >/dev/null
sleep "${SHOOT_WAIT:-4}"
xcrun simctl io "$DEVICE" screenshot "$OUT" >/dev/null 2>&1
