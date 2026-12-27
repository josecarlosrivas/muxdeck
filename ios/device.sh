#!/bin/bash
# Build a signed development copy and install it on a paired device. Run on a Mac, in ios/,
# inside the logged-in session (signing needs the login keychain).
# usage: ./device.sh <device udid>
export PATH=$PATH:/opt/homebrew/bin
cd "$(dirname "$0")"
DEV=$1
# Optional, untracked: ASC_KEY_ID, ASC_ISSUER_ID.
[ -f "$HOME/.muxdeck-ios.env" ] && . "$HOME/.muxdeck-ios.env"
xcodegen generate >/dev/null 2>&1 || { echo "xcodegen failed"; exit 1; }
# With ASC_KEY_ID and ASC_ISSUER_ID set (and the key file in
# ~/.appstoreconnect/private_keys/), signing uses an App Store Connect API key
# instead of an Xcode account sign-in.
KEY=()
if [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ]; then
  KEY=(-authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
       -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi
xcodebuild -scheme Muxdeck -configuration Debug -derivedDataPath build-device \
  -destination "id=$DEV" -allowProvisioningUpdates -allowProvisioningDeviceRegistration "${KEY[@]}" \
  build > build-device.log 2>&1
grep -E "error:|BUILD" build-device.log | sort -u | head -30
grep -q "BUILD SUCCEEDED" build-device.log || { echo "build failed; nothing installed"; exit 1; }
APP=build-device/Build/Products/Debug-iphoneos/Muxdeck.app
[ -d "$APP" ] || { echo "no app built"; exit 1; }
xcrun devicectl device install app --device "$DEV" "$APP" 2>&1 | tail -6
echo "device.sh finished"
