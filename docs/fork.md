# Testing and maintaining the clipboard encryption fork

## Build a local copy

Use the [local signing identity](signing.md#1-create-the-tinycast-self-signed-identity-once)
on each build. Check for an existing identity before creating one. A self-signed identity can
appear as untrusted in Keychain Access. You do not need to make it a trusted system root.

```sh
security find-identity -p codesigning | grep 'Tinycast Self-Signed'
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
  -destination "platform=macOS,arch=arm64" -derivedDataPath build/DerivedData \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Tinycast Self-Signed" \
  OTHER_CODE_SIGN_FLAGS="--timestamp=none" build -quiet
app=build/DerivedData/Build/Products/Release/Tinycast.app
codesign --verify --deep --strict --verbose=2 "$app"
open "$app"
```

Release uses `com.giggiux.tinycast`. Debug uses `com.giggiux.tinycast.dev` with its own preferences,
clipboard history and Keychain entries. The default Xcode project version is 0.1.0.
These local builds have no upstream binary update channel.

For a first test, copy a disposable phrase and screenshot. Check search, the inline preview,
copy and paste, and the same items after a restart. In Settings → Backup, export Clipboard History
alone with a strong passphrase. Try importing with the wrong passphrase first, then the correct one.
Repeated imports should skip duplicates. Keep the export and its passphrase before changing signers.
A new signer may need fresh approval to access the local database key or Accessibility.

## iCloud Keychain for backup passphrases

The self-signed build uses manual backup passphrases. Generate a unique passphrase in your
password manager, save it there, and enter it twice when exporting Clipboard History.
To restore it, select the archive in Settings → Backup and enter the same passphrase.
The app hides the iCloud Keychain controls and never saves or retrieves backup passwords
on this build. The separate local database key stays in the Mac’s login Keychain.

### Optional Personal Team build

Sign into Xcode → Settings → Apple Accounts. Apple lists [Keychain Sharing for free accounts](https://developer.apple.com/help/account/reference/supported-capabilities-macos).
Use your Personal Team ID for the first build. Xcode can register this Mac, manage a development
certificate and request a profile. No CloudKit container, release workflow or notarization is needed.

```sh
./Scripts/build-personal.sh YOURTEAMID
open "build/PersonalTeam/DerivedData/Build/Products/Release/Tinycast Personal.app"
```

The script verifies the signature and Keychain group and prints the profile expiration in UTC.
It saves the team ID in the ignored `build/PersonalTeam/team-id` file. Free provisioning
[expires after seven days](https://developer.apple.com/help/account/basics/about-your-developer-account).
To renew, quit Tinycast Personal and run `./Scripts/build-personal.sh` again. If you have cleared
the build folder, supply your team ID again. Renewal needs Xcode signed in and network access.

Tinycast Personal uses `com.giggiux.tinycast.personal`. Its settings, Accessibility permission,
local key and clipboard history are separate. Quit the other copy before opening this one to
avoid duplicate clipboard capture and shortcut conflicts. To move history between builds, use
an encrypted clipboard export and enter its passphrase on import.

Use the same signing team, bundle ID and Keychain group on each Mac. Sign in to the same Apple
Account and enable [iCloud Passwords & Keychain](https://support.apple.com/en-us/109016) on both.
Choose **Save passphrase in iCloud Keychain** when exporting, transfer the archive separately,
then import it on the other Mac with the passphrase blank. Keep an independent recovery copy.
Only the backup password uses [Keychain synchronization](https://developer.apple.com/documentation/security/ksecattrsynchronizable).
The local database key stays on its original Mac.

## Watch stable upstream releases

Run `./Scripts/check-upstream-release.sh` from this checkout with an authenticated GitHub CLI.
It reads the [latest stable release](https://github.com/abue-ammar/tinycast/releases/latest)
and checks whether its local tag is an ancestor of the current commit. It never fetches or merges.
Exit code 0 means included, 10 means review the release or fetch its missing tag, and 1 means
the check failed. A local Codex schedule can run this check without enabling Actions on a public fork.

For review, start with committed work on a clean branch. Fetch the exact release tag from
`upstream`, then compare it with the fork. Replace the example tag with the reported version.

```sh
tag=v0.23.0
git fetch upstream tag "$tag"
git log --oneline "HEAD..$tag"
git diff --stat "HEAD...$tag"
```

Review clipboard storage, backup formats, helper protocols, dependencies, signing and updater
changes before integrating. Run the [test suite and lint](testing.md#definition-of-done),
then rebuild locally and test restoration from a prior encrypted export.
