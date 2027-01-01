#!/bin/bash
# Optional Personal Team build for iCloud Keychain. Keep the self-signed app independent.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

out=build/PersonalTeam
team=${1:-}
if [[ -z "$team" && -f "$out/team-id" ]]; then team=$(cat "$out/team-id"); fi
if [[ ! "$team" =~ ^[A-Z0-9]{10}$ || $# -gt 1 ]]; then
    echo "Usage: $0 PERSONAL_TEAM_ID (needed only on the first build)" >&2
    exit 2
fi
mkdir -p "$out"
entitlements="$out/TinycastKeychain.entitlements"
cp Tinycast/Tinycast.entitlements "$entitlements"
plutil -insert keychain-access-groups -json '["$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)"]' "$entitlements"

xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$out/DerivedData" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$team" \
    TINYCAST_BUNDLE_IDENTIFIER=com.giggiux.tinycast.personal TINYCAST_PRODUCT_NAME="Tinycast Personal" \
    TINYCAST_URL_SCHEME=tinycast-personal TINYCAST_ENTITLEMENTS="$entitlements" build -quiet

app="$out/DerivedData/Build/Products/Release/Tinycast Personal.app"
codesign --verify --deep --strict "$app"
test -f "$app/Contents/embedded.provisionprofile"
group=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -extract keychain-access-groups.0 raw -)
if [[ "$group" != "$team.com.giggiux.tinycast.personal" ]]; then
    echo "Unexpected Keychain access group. Check the signing configuration." >&2
    exit 1
fi
printf '%s\n' "$team" > "$out/team-id"
echo "Verified $app"
security cms -D -i "$app/Contents/embedded.provisionprofile" | plutil -extract ExpirationDate raw -
