#!/bin/bash
# Build for the simulator and screenshot each screen on example data. Run on a Mac, in ios/.
# usage: ./shoot.sh <simulator udid> <tag> [screens...]      screens: signin home deck
# DECK_URL=http://127.0.0.1:8300 loads a real deck from a daemon on this Mac.
export PATH=$PATH:/opt/homebrew/bin
cd "$(dirname "$0")"
SIM=$1; TAG=$2; shift 2
SCREENS=${@:-signin home deck}
OUT=${SHOTS:-$HOME/logs/shots}; mkdir -p "$OUT"
ID=com.josecarlosrivas.muxdeck
xcodegen generate >/dev/null 2>&1 || { echo "xcodegen failed"; exit 1; }
xcodebuild -scheme Muxdeck -derivedDataPath build -destination "id=$SIM" CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|warning: unre|BUILD" | head -40
APP=build/Build/Products/Debug-iphonesimulator/Muxdeck.app
[ -d "$APP" ] || exit 1
xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1
xcrun simctl install "$SIM" "$APP"
for s in $SCREENS; do
  xcrun simctl terminate "$SIM" $ID >/dev/null 2>&1
  case $s in
    signin) xcrun simctl launch "$SIM" $ID >/dev/null ;;
    *) xcrun simctl launch "$SIM" $ID -example true -screen "$s" ${DECK_URL:+-deck "$DECK_URL"} >/dev/null ;;
  esac
  sleep ${WAIT:-9}
  # A folding iPhone has two displays: 1 = outside screen, 3 = inside screen.
  if xcrun simctl io "$SIM" screenshot "$OUT/$TAG-$s.png" >/dev/null 2>&1; then echo "shot $TAG-$s"
  else
    xcrun simctl io "$SIM" screenshot --display=1 "$OUT/$TAG-$s-out.png" >/dev/null 2>&1 && echo "shot $TAG-$s-out"
    xcrun simctl io "$SIM" screenshot --display=3 "$OUT/$TAG-$s-in.png" >/dev/null 2>&1 && echo "shot $TAG-$s-in"
  fi
done
