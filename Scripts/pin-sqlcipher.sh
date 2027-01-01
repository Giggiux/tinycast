#!/bin/bash
# Scheme post-action. Xcode must finish signing embedded code before its final CDHash is known.
set -euo pipefail

[[ "$CONFIGURATION" == Release && "$CODE_SIGNING_ALLOWED" == YES ]] || exit 0
[[ "$CODE_SIGN_IDENTITY" == "Tinycast Self-Signed" ]] || exit 0
app="$TARGET_BUILD_DIR/$WRAPPER_NAME"
framework="$app/Contents/Frameworks/SQLCipher.framework"
work=$(mktemp -d "$TEMP_DIR/sqlcipher-signing.XXXXXXXX")
trap 'rm -f "$work/entitlements.plist" "$work/constraint.plist"; rmdir "$work"' EXIT

# Keep hardened runtime. Replace its Team ID check with an exact match for this framework.
codesign --verify --deep --strict "$app"
hash=$(codesign --display --arch arm64 --verbose=3 "$framework" 2>&1 | sed -n 's/^CDHash=//p')
if [[ ! "$hash" =~ ^[0-9a-f]{40}$ ]]; then
    echo "error: Missing SQLCipher code directory hash" >&2
    exit 1
fi
plutil -create xml1 "$work/constraint.plist"
plutil -insert cdhash -data "$(echo "$hash" | xxd -r -p | base64)" "$work/constraint.plist"
codesign --validate-constraint "$work/constraint.plist"
cp "$SRCROOT/$CODE_SIGN_ENTITLEMENTS" "$work/entitlements.plist"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.cs.disable-library-validation bool true' "$work/entitlements.plist"
codesign --force --sign "$CODE_SIGN_IDENTITY" --timestamp=none --options runtime \
    --entitlements "$work/entitlements.plist" --library-constraint "$work/constraint.plist" \
    --enforce-constraint-validity "$app"
codesign --verify --deep --strict "$app"
