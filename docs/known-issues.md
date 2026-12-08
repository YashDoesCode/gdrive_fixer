# Known issues with macOS File Provider and Google Drive for desktop

Each issue below was researched from official documentation and verified against this Mac before implementing removal logic.

## 1. fileproviderctl on this Mac has no evict subcommand
- Problem: fileproviderctl on this Mac (macOS 27.2.1, Build 26B131) has no evict subcommand.
- Verification command: fileproviderctl --help
- Observed output: Commands listed are dump, diagnose, evaluate, check | repair, and obfuscate.
- Source: https://developer.apple.com/documentation/fileprovider and verified on disk via fileproviderctl --help.
- Handling: Option 1 checks Accessibility permission first, reads Finder File/Offline access menu titles, enforces a hard denylist (Trash, Delete, Move, Rename, Duplicate, Compress) and an exact allowlist (Remove Download, Online only), verifies each item one-by-one after acting, and stops on the first verification failure. Use --test-one <path> to test on a single file with extra confirmation, or GDF_EVICT_CMD / GDF_OFFLINE_OFF_CMD in tests.

## 2. Re-downloading after eviction when Available offline is set
- Problem: If an item is pinned (Available offline / isKeepDownloaded = 1), evicting its local copy causes File Provider or Google Drive to immediately re-download it.
- Source: https://support.google.com/drive/answer/12178485 and https://developer.apple.com/documentation/fileprovider/nsfileprovidermanager
- Handling: Option 1 checks isKeepDownloaded via fileproviderctl evaluate and clears the offline/pinned state locally before attempting eviction.

## 3. Distinguishing downloaded files from cloud-only placeholders
- Problem: Cloud-only placeholders in ~/Library/CloudStorage/GoogleDrive-* appear in directory listings with full logical file sizes, even though they occupy zero or minimal local blocks.
- Source: https://developer.apple.com/documentation/fileprovider and verified on disk via ls -lO (shows compressed,dataless) and fileproviderctl evaluate (shows isDownloaded).
- Handling: Option 1 filters out dataless items (-flags +dataless) and verifies local disk usage via stat / du so cloud-only placeholders are never listed.

## 4. Deleting or moving files inside CloudStorage deletes them from Google Drive
- Problem: Files under ~/Library/CloudStorage/GoogleDrive-*/ are live File Provider items synced to Google Drive. Running rm, mv, or Finder delete on them deletes the cloud copy.
- Source: https://support.google.com/drive/answer/12178485
- Handling: The tool enforces a strict guard prohibiting rm, mv, cp, or Trash operations anywhere under ~/Library/CloudStorage/. Only eviction and local offline-unpinning are permitted.

## 5. Clearing DriveFS data while Google Drive is running
- Problem: Removing caches, logs, or canceled_uploads while Google Drive for desktop is running can corrupt active state or leave locked file handles.
- Source: https://support.google.com/drive/answer/2565956
- Handling: Option 2 quits Google Drive cleanly via osascript and verifies exit with pgrep before touching any DriveFS path, then relaunches it afterward.

## 6. lost_and_found and canceled_uploads may contain the only copy of a file
- Problem: When Drive for desktop encounters a sync conflict or a cancelled upload, lost_and_found/ and canceled_uploads/ may contain the only local copy of a file moved into Drive.
- Source: https://support.google.com/drive/answer/2565956
- Handling: Option 2 keeps both categories unticked by default, prints a warning before selection, and moves selected items to the macOS Trash via Finder osascript so Put Back remains available.

## 7. Multiple Google accounts and special characters in mount paths
- Problem: Two accounts are signed in, and a File Provider mount folder name can contain spaces, parentheses, and Unicode whitespace (verified on disk: GoogleDrive-<email> (08-12-26 8:09 PM)).
- Source: Verified on disk via ls -la ~/Library/CloudStorage/.
- Handling: All path traversal and command arguments use null-delimited streams (find -print0), double-quoted bash 3.2 variables, and array-safe handling.

## 8. Packages, app bundles, open files, and Google Docs shortcuts
- Problem: macOS packages/bundles (.app, etc.) are directories treated as single items in Finder; open files cannot be evicted; Google Docs/Sheets/Slides (.gdoc, .gsheet) are tiny shortcut pointers.
- Source: https://support.google.com/drive/answer/12178485
- Handling: If eviction fails for an open file, bundle, or shortcut, Option 1 reports the failure reason and skips it without falling back to any destructive action.
