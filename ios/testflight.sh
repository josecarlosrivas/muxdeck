#!/bin/bash
# Archive a release build and upload it to TestFlight. Run on a Mac, in ios/,
# inside the logged-in session. Needs ASC_KEY_ID and ASC_ISSUER_ID (see README)
# and an app record in App Store Connect for the bundle id.
export PATH=$PATH:/opt/homebrew/bin
cd "$(dirname "$0")"
[ -f "$HOME/.muxdeck-ios.env" ] && . "$HOME/.muxdeck-ios.env"
[ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] || { echo "ASC_KEY_ID and ASC_ISSUER_ID are required"; exit 1; }
ID=com.josecarlosrivas.muxdeck
BUILD=${BUILD:-$(date +%Y%m%d%H%M)}
KEY=(-authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
     -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
# An App Manager key cannot use Apple's cloud-held distribution certificate, so the
# upload is signed with the local one and a profile made for it through the API.
# PROFILE_FRESH=1 forces a new profile.
PROFILE=${PROFILE_NAME:-Muxdeck}
python3 asc_profile.py "$ASC_KEY_ID" "$ASC_ISSUER_ID" $ID "$PROFILE" ${PROFILE_FRESH:+--fresh} || exit 1
xcodegen generate >/dev/null 2>&1 || { echo "xcodegen failed"; exit 1; }
rm -rf build-release/Muxdeck.xcarchive build-release/export
mkdir -p build-release
xcodebuild -scheme Muxdeck -configuration Release -destination "generic/platform=iOS" \
  -derivedDataPath build-release/dd -archivePath build-release/Muxdeck.xcarchive \
  -allowProvisioningUpdates "${KEY[@]}" CURRENT_PROJECT_VERSION="$BUILD" \
  archive > build-release/archive.log 2>&1
grep -E "error:|ARCHIVE" build-release/archive.log | sort -u | head -20
[ -d build-release/Muxdeck.xcarchive ] || { echo "archive failed; nothing uploaded"; exit 1; }
GOT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" build-release/Muxdeck.xcarchive/Products/Applications/Muxdeck.app/Info.plist)
[ "$GOT" = "$BUILD" ] || { echo "archive has build $GOT, expected $BUILD; nothing uploaded"; exit 1; }
cat > build-release/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key><dict><key>$ID</key><string>$PROFILE</string></dict>
  <key>teamID</key><string>2SDFN3YMRV</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath build-release/Muxdeck.xcarchive \
  -exportOptionsPlist build-release/ExportOptions.plist -exportPath build-release/export \
  -allowProvisioningUpdates "${KEY[@]}" > build-release/upload.log 2>&1
grep -E "error:|rror |Upload|EXPORT" build-release/upload.log | sort -u | head -20
grep -q "EXPORT SUCCEEDED" build-release/upload.log && echo "uploaded build $BUILD" || { echo "upload failed"; exit 1; }
