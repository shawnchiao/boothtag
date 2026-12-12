#!/bin/bash
# Build a signed, notarized Boothtag-<version>.dmg in build/release/.
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate in the login keychain
#   - DEVELOPMENT_TEAM set in Config/Local.xcconfig (or TEAM_ID in the environment)
#   - notary credentials saved under a keychain profile:
#       xcrun notarytool store-credentials boothtag-notary --apple-id <apple-id> --team-id <team-id>
#
# The version comes from CFBundleShortVersionString in project.yml.
# Set NOTARY_PROFILE to use a different keychain profile name.

set -euo pipefail

cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-boothtag-notary}"
OUT="build/release"

step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nerror: %s\n' "$*" >&2; exit 1; }

# Submits a file for notarization and waits. Stops the script unless Apple accepts it.
notarize() {
  local file="$1" log
  log="$(xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait 2>&1)" || true
  printf '%s\n' "$log"
  if ! grep -q 'status: Accepted' <<<"$log"; then
    local id
    id="$(sed -n 's/^ *id: //p' <<<"$log" | head -1)"
    fail "notarization of $file was not accepted. Details: xcrun notarytool log ${id:-<id>} --keychain-profile $PROFILE"
  fi
}

step "Checking prerequisites"
TEAM="${TEAM_ID:-}"
if [[ -z "$TEAM" && -f Config/Local.xcconfig ]]; then
  TEAM="$(sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Z0-9]*\).*/\1/p' Config/Local.xcconfig | head -1)"
fi
[[ -n "$TEAM" ]] || fail "no team ID. Set DEVELOPMENT_TEAM in Config/Local.xcconfig or TEAM_ID in the environment."

IDENTITY="$(security find-identity -v -p codesigning | grep "Developer ID Application" | grep "($TEAM)" | head -1 | awk '{print $2}')"
[[ -n "$IDENTITY" ]] || fail "no \"Developer ID Application\" certificate for team $TEAM in the keychain."

xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
  || fail "no notary credentials under the keychain profile \"$PROFILE\". See the top of this script."

command -v xcodegen >/dev/null || fail "xcodegen is not installed (brew install xcodegen)."

rm -rf "$OUT"
mkdir -p "$OUT"

step "Generating the Xcode project"
xcodegen generate --quiet

step "Archiving"
xcodebuild -project Boothtag.xcodeproj -scheme Boothtag -configuration Release \
  -archivePath "$OUT/Boothtag.xcarchive" -derivedDataPath "$OUT/DerivedData" \
  -quiet archive

step "Exporting with Developer ID"
cat >"$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>teamID</key><string>$TEAM</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/Boothtag.xcarchive" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/export" -quiet

APP="$OUT/export/Boothtag.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$OUT/Boothtag-$VERSION.dmg"

step "Checking the app's signature"
codesign --verify --deep --strict "$APP"
SIG="$(codesign -dvv "$APP" 2>&1)"
grep -q "Authority=Developer ID Application" <<<"$SIG" || fail "the app is not signed with Developer ID."
grep -q "runtime" <<<"$SIG" || fail "the app does not have the hardened runtime."

step "Notarizing the app"
ditto -c -k --keepParent "$APP" "$OUT/Boothtag.zip"
notarize "$OUT/Boothtag.zip"
xcrun stapler staple "$APP"
rm "$OUT/Boothtag.zip"

step "Building the disk image"
mkdir -p "$OUT/dmg"
ditto "$APP" "$OUT/dmg/Boothtag.app"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -volname Boothtag -srcfolder "$OUT/dmg" -ov -format UDZO -quiet "$DMG"
rm -rf "$OUT/dmg"
codesign --sign "$IDENTITY" --timestamp "$DMG"

step "Notarizing the disk image"
notarize "$DMG"
xcrun stapler staple "$DMG"

step "Checking Gatekeeper"
xcrun stapler validate "$APP"
xcrun stapler validate "$DMG"
GK="$(spctl -a -vv "$APP" 2>&1)" || true
printf '%s\n' "$GK"
grep -q "source=Notarized Developer ID" <<<"$GK" || fail "Gatekeeper does not accept the app."
GK="$(spctl -a -t open --context context:primary-signature -vv "$DMG" 2>&1)" || true
printf '%s\n' "$GK"
grep -q "source=Notarized Developer ID" <<<"$GK" || fail "Gatekeeper does not accept the disk image."

step "Done"
echo "$DMG"
shasum -a 256 "$DMG"
