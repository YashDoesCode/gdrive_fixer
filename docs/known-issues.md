# Known issues with macOS File Provider and Google Drive for desktop

Each issue below was researched from official documentation and verified against this Mac before implementing removal logic.

## 1. fileproviderctl evict removed in macOS 14.4+
- Problem: Starting in macOS 14.4, Apple removed the evict and materialize subcommands from /usr/bin/fileproviderctl. On macOS 27.2.1 (Build 26B131), fileproviderctl --help only exposes dump, diagnose, evaluate, check|repair, and obfuscate.
- Source: https://developer.apple.com/documentation/fileprovider and verified on disk via fileproviderctl --help.
- Handling: The tool cannot rely on fileproviderctl evict. Option 1 uses osascript Finder UI automation to trigger Remove Download (and Online only when Available offline is set), with GDF_EVICT_CMD and GDF_OFFLINE_OFF_CMD environment overrides for testing.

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

## 6. lost_and_found may contain detached unsynced files
- Problem: When Drive for desktop encounters a sync conflict or permission error, it may move unsynced local files into lost_and_found/.
- Source: https://support.google.com/drive/answer/2565956
- Handling: Option 2 never permanently deletes lost_and_found contents; it moves them to the macOS Trash via Finder osascript so Put Back remains available.

## 7. Multiple Google accounts and special characters in mount paths
- Problem: Two accounts are signed in, and a File Provider mount folder name can contain spaces, parentheses, and Unicode whitespace (verified on disk: GoogleDrive-<email> (08-12-26 8:09 PM)).
- Source: Verified on disk via ls -la ~/Library/CloudStorage/.
- Handling: All path traversal and command arguments use null-delimited streams (find -print0), double-quoted bash 3.2 variables, and array-safe handling.

## 8. Packages, app bundles, open files, and Google Docs shortcuts
- Problem: macOS packages/bundles (.app, etc.) are directories treated as single items in Finder; open files cannot be evicted; Google Docs/Sheets/Slides (.gdoc, .gsheet) are tiny shortcut pointers.
- Source: https://support.google.com/drive/answer/12178485
- Handling: If eviction fails for an open file, bundle, or shortcut, Option 1 reports the failure reason and skips it without falling back to any destructive action.
