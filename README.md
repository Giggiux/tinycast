<img src="docs/images/icon.png" alt="" width="80" align="right">

# Tinycast with encrypted clipboard history

I wanted a native, open-source alternative to Raycast that could keep years of clipboard history.
[Upstream Tinycast](https://github.com/abue-ammar/tinycast) already covered the rest of my daily
routine, from launching apps and finding files to moving windows with custom shortcuts and
converting currencies and time zones.

The longer I keep my history, the more private messages, work documents and screenshots it
can accumulate. The version I forked stored clipboard text and its search indexes in a plaintext
SQLite database, with images in separate PNG files. I wanted to keep fast search while
encrypting that archive on disk.

> **Personal fork, maintained as time permits.** I build this for myself and pull in upstream
> changes when I can. Expect occasional breakage and gaps between updates. There are no stable
> releases, guaranteed security fixes or support commitments. Keep a tested backup.

## What changes

| What Tinycast saves | How this fork protects it |
| --- | --- |
| Clipboard text, file paths, metadata, recognized text and full-text search indexes | SQLCipher encrypts the database with a random 256-bit key stored in this Mac’s login Keychain. |
| Captured images, thumbnails and previews | Tinycast encrypts each file with AES-256-GCM using a separate key derived from the database key. It decrypts images in memory for viewing and pasting. |
| Clipboard history in a backup | A separate passphrase protects each clipboard record and its embedded image. You can restore the export on another Mac without the original Keychain. |

If Tinycast cannot unlock the database, it stops recording until access is restored. It never
falls back to writing plaintext. If you permanently lose the local key, **you’ll need an encrypted
export and its passphrase to recover your history**.

This protection covers [local storage](docs/features/clipboard.md#store). The macOS pasteboard,
original files you copy in Finder, optional clipboard sync and older snapshots are outside its
scope. Image filenames, sizes and dates remain visible. Captured images paste as pixels, so apps
that require a file path cannot use them directly.

## Build and use the fork

Homebrew and the official Tinycast downloads install upstream. To run this version, build from
source on an Apple silicon Mac with macOS 26 or newer and Xcode 27 with Swift 6.4 or newer.

1. Clone [this repository](https://github.com/Giggiux/tinycast). While [PR #1](https://github.com/Giggiux/tinycast/pull/1)
   is open, check out `clipboard-encryption`.
2. Create the [local signing identity](docs/signing.md#1-create-the-tinycast-self-signed-identity-once)
   if you don’t already have one, then follow the [Release build and launch steps](docs/fork.md#build-a-local-copy).
   Keep using the same identity for rebuilds. The self-signed build requires no paid Apple Developer membership.
3. Quit any other copy of Tinycast. Open **Settings → Clipboard**, turn on **Enable Clipboard History**
   and choose **Keep history for → Forever** if you want unlimited retention. Encryption is automatic.
   The fork keeps its own history and leaves your upstream database untouched.
4. Copy a test phrase and a screenshot. Run **Clipboard History** in the launcher, search for the
   phrase and preview the screenshot. Quit and reopen Tinycast to check both are still there.

### Back up and restore history

Clipboard history is opt-in. The launcher’s quick export leaves it out.

1. Open **Settings → Backup** and select **Clipboard History**. Deselect other categories if you
   only want to export clips.
2. Generate a unique passphrase of at least 12 characters, save it in your password manager,
   enter it twice and click **Export…**. Keep the resulting `.tinycast` file somewhere safe.
3. To restore, open **Settings → Backup → Choose…** in this fork, select the file and
   **Clipboard History**, enter the passphrase and click **Import**. Tinycast skips duplicates,
   encrypts restored items with the destination Mac’s key and regenerates thumbnails.

**Only the clipboard content is encrypted in the [backup file](docs/features/backup.md#inside-the-file).**
Other selected categories, the manifest, item counts and record sizes remain visible.

The self-signed build leaves passphrase storage to you. The [optional Personal Team build](docs/fork.md#optional-personal-team-build)
can save backup passphrases in iCloud Keychain. The local database key stays on its original Mac.

## Clipboard search performance

With one million text clips, the median search took **1.62 ms** with encryption and **0.77 ms**
with upstream SQLite. The difference was larger for slower searches. The 95th percentile (p95)
rose from **12.39 ms** to **22.16 ms**.

| Text clips | SQLite median | SQLCipher median | SQLite p95 | SQLCipher p95 |
| ---: | ---: | ---: | ---: | ---: |
| 10,000 | 0.24 ms | 0.29 ms | 0.80 ms | 0.99 ms |
| 100,000 | 0.43 ms | 1.00 ms | 6.02 ms | 10.76 ms |
| 1,000,000 | 0.77 ms | 1.62 ms | 12.39 ms | 22.16 ms |

These are results from one run on an Apple M3 Max with 64 GB of memory, macOS 27.2.1 and
Xcode 27.3, comparing upstream `ceb189f3` with this fork at `9618a478`. Loading the million
synthetic clips into an empty database took 24.7 seconds with SQLite and 51.8 seconds with
SQLCipher. That bulk import is timed separately from search.

To reproduce the comparison from a full clone, run the following command from the repository root.

```sh
./Scripts/benchmark-clipboard.sh 10000 100000 1000000
```

The [benchmark](Scripts/ClipboardBenchmark/Benchmark.swift) runs the original SQLite store
and the fork’s SQLCipher store in separate optimized processes with disposable data. For each
history size it warms up with 40 searches, then times 400 searches split evenly between broad,
customer-specific, unique and missing matches. It verifies every result count. These times cover
warm text searches only. They exclude app startup, Keychain access, UI rendering, image processing
and backups.

## Updates and upstream

This build has no automatic binary updates. Run `./Scripts/check-upstream-release.sh` with an
authenticated GitHub CLI to [check for upstream releases](docs/fork.md#watch-stable-upstream-releases).
The script reports what needs review without fetching or merging changes.

Tinycast is the work of [abue-ammar and contributors](https://github.com/abue-ammar/tinycast).
See the [upstream documentation](https://tinycast.dev/docs/) for the launcher’s other features
or [support the original project](https://tinycast.dev/support).

## License

Tinycast is licensed under the [AGPL-3.0 license](LICENSE).
