# gdrive_fixer

Local-only macOS disk cleanup tool for Google Drive for desktop.

## The local-only rule

- This tool only operates on files stored on your Mac's local disk.
- It makes zero network calls, uses no Drive API, and changes nothing in your Google Drive cloud storage.
- Inside ~/Library/CloudStorage/GoogleDrive-*/, the tool never runs rm, mv, cp, or Finder delete, and never moves anything to the Trash. Moving or trashing a file there deletes it from Google Drive.
- Nothing on your Mac is permanently deleted. Option 2 moves leftovers to the macOS Trash so you can use Put Back.

## What each option does

1) Remove downloaded copies of Drive files from this Mac
- Scans every GoogleDrive-* mount under ~/Library/CloudStorage/ for items that take up local disk space (downloaded files/folders and items marked Available offline).
- Skips cloud-only dataless placeholders.
- Shows an interactive checklist (all unchecked by default).
- For each selected item: turns off Available offline locally if set, then triggers Finder's Remove Download via osascript (Apple removed fileproviderctl evict in macOS 14.4+).
- Verifies the item remains visible in your Drive folder after eviction and prints space freed plus free disk space before and after.

2) Clean Drive caches, crash reports and cancelled uploads (moved to Trash)
- Prompts to quit Google Drive cleanly via osascript and verifies exit with pgrep before touching ~/Library/Application Support/Google/DriveFS.
- Shows verified disposable categories (all checked by default): Crashpad contents, DriveFS Logs (except active logs), canceled_uploads contents, lost_and_found contents, per-account content_cache and thumbnails_cache contents, and File Provider extension logs.
- Moves selected items to the macOS Trash via Finder delete (preserving Put Back), then restarts Google Drive.
- Prints a summary table and reminds you that disk space is only freed once you empty the Trash.

## Install

Run the installer to symlink gdrive-fixer into ~/.local/bin:

```bash
./install.sh
```

If ~/.local/bin is not on your PATH, install.sh prints the export line to add to ~/.zshrc.

## Usage

Double-click gdrive-fixer.command in Finder to open Terminal and launch the menu.

Or run directly from Terminal:

```bash
./gdrive-fixer --dry-run
./gdrive-fixer --help
./gdrive-fixer
```

Logs for every run are written to ~/Library/Logs/gdrive_fixer/<timestamp>.log.

## Checklist picker keys

- A: select all visible items
- N: deselect all visible items
- <number>: toggle one row (for example: 4)
- <start>-<end>: toggle a range (for example: 3-9)
- <n1>,<n2>,...: toggle a list (for example: 2,5,7)
- F: filter items by text (empty clears the filter)
- P or next: next page
- E <number>: expand a grouped folder row into its child items
- Enter: continue to confirmation (defaults to No: y/N)
- Q: cancel and return to the menu without changing anything

## What the tool never touches and why

- CloudStorage files: never deleted, moved, copied, or trashed, because File Provider syncs those operations to Google Drive cloud storage.
- SQLite databases (.db, .db-shm, .db-wal, metadata_sqlite_db): protected to avoid corrupting DriveFS sync state.
- Runtime lock and flag files (pid.txt, SingleInstance.lock, flags_fetched, server_feature_flags, cello_assert_history, Resources/, canceled_upload_migrated, my-drive, local_folders): protected so DriveFS configuration and account links remain intact.
- Account folders as a whole: only verified disposable cache subfolders (content_cache and thumbnails_cache) are ever touched inside an account directory.

## Emptying Trash and undoing changes

- Option 2 moves leftovers to the macOS Trash. Disk space is only reclaimed after you empty the Trash.
- To undo Option 2: open Trash in Finder, right-click the item, and choose Put Back.
- To undo Option 1: double-click the file in Finder (or right-click and choose Available offline) to download it from Google Drive again.

## Known issues and references

See docs/drivefs-layout.md for the verified on-disk layout and docs/known-issues.md for full details.

- fileproviderctl evict removed in macOS 14.4+: https://developer.apple.com/documentation/fileprovider
- Available offline re-download behavior: https://support.google.com/drive/answer/12178485
- DriveFS troubleshooting and lost_and_found: https://support.google.com/drive/answer/2565956
- Advanced Drive for desktop configuration: https://knowledge.workspace.google.com/admin/drive/advanced-drive-for-desktop-configuration
- ShellCheck wiki: https://www.shellcheck.net/wiki/
