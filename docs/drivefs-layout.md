# Google Drive for desktop macOS layout

This document maps every Google Drive for desktop location verified on macOS 27.2.1 (Build 26B131) before any cleanup or eviction logic is run. Account IDs, email addresses, and user file names are replaced with placeholders.

## Synced CloudStorage mounts (File Provider)

| Path | Purpose | Tool action | Source |
| :--- | :--- | :--- | :--- |
| ~/Library/CloudStorage/GoogleDrive-<email>/ | File Provider mount root for a Google account | Option 1 scans only; never rm/mv/cp/Trash | https://support.google.com/drive/answer/12178485 |
| ~/Library/CloudStorage/GoogleDrive-<email>/My Drive/ | Synced My Drive files and folders (dataless placeholders or local copies) | Option 1 unpins and evicts local copies only | https://developer.apple.com/documentation/fileprovider |
| ~/Library/CloudStorage/GoogleDrive-<email>/.Encrypted/ | Encrypted File Provider internal folder | Never touched | Verified on disk: ls -la ~/Library/CloudStorage/GoogleDrive-<email>/ |
| ~/Library/CloudStorage/GoogleDrive-<email>/.Trash/ | Drive File Provider trash folder | Never touched | Verified on disk: ls -la ~/Library/CloudStorage/GoogleDrive-<email>/ |
| ~/Library/CloudStorage/GoogleDrive-<email>/.shortcut-targets-by-id/ | Internal shortcut target links | Never touched | Verified on disk: ls -la ~/Library/CloudStorage/GoogleDrive-<email>/ |

## DriveFS application support

Verified on disk with: ls -la ~/Library/Application\ Support/Google/DriveFS/ and du -sh ~/Library/Application\ Support/Google/DriveFS/*

| Path | Purpose | Tool action | Source |
| :--- | :--- | :--- | :--- |
| ~/Library/Application Support/Google/DriveFS/canceled_uploads/ | Leftover files from cancelled or failed uploads | Option 2 moves contents to Trash | Verified on disk: du -sh ~/Library/Application\ Support/Google/DriveFS/* |
| ~/Library/Application Support/Google/DriveFS/canceled_upload_migrated | Empty migration marker file | Never touched | Verified on disk: ls -la ~/Library/Application\ Support/Google/DriveFS/ |
| ~/Library/Application Support/Google/DriveFS/Crashpad/ | Crashpad crash dump reports and metadata | Option 2 moves contents to Trash | Verified on disk: ls -la ~/Library/Application\ Support/Google/DriveFS/Crashpad/ |
| ~/Library/Application Support/Google/DriveFS/Logs/ | DriveFS runtime logs and startup traces | Option 2 moves contents to Trash (except current log) | Verified on disk: ls -la ~/Library/Application\ Support/Google/DriveFS/Logs/ |
| ~/Library/Application Support/Google/DriveFS/lost_and_found/ | Detached unsynced files from sync conflicts | Option 2 moves contents to Trash (recoverable via Put Back) | https://support.google.com/drive/answer/2565956 |
| ~/Library/Application Support/Google/DriveFS/Resources/ | Application resources | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/root_preference_sqlite.db* | Account and root preferences SQLite DB (-shm, -wal) | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/experiments.db | Experiments SQLite DB | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/metrics_store_sqlite.db | Metrics SQLite DB | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/pid.txt | Running process ID file | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/SingleInstance.lock | Single-instance lock file | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/flags_fetched | Feature flag fetch marker | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/server_feature_flags | Cached server feature flags | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/cello_assert_history | Assert history state file | Never touched (protected) | User constraint and verified on disk |
| ~/Library/Application Support/Google/DriveFS/<account_id>/ | Per-account state directory | Never touched as a whole (protected) | User constraint and verified on disk |

## Per-account DriveFS subfolders

Verified on disk with: ls -la ~/Library/Application\ Support/Google/DriveFS/<account_id>/ and du -sh ~/Library/Application\ Support/Google/DriveFS/<account_id>/*

| Path | Purpose | Tool action | Source |
| :--- | :--- | :--- | :--- |
| ~/Library/Application Support/Google/DriveFS/<account_id>/content_cache/ | Local streaming/offline content cache chunks | Option 2 moves contents to Trash when Drive is quit | https://knowledge.workspace.google.com/admin/drive/advanced-drive-for-desktop-configuration |
| ~/Library/Application Support/Google/DriveFS/<account_id>/thumbnails_cache/ | Cached file thumbnails | Option 2 moves contents to Trash when Drive is quit | Verified on disk: du -sh ~/Library/Application\ Support/Google/DriveFS/<account_id>/* |
| ~/Library/Application Support/Google/DriveFS/<account_id>/*_sqlite.db* | Account metadata, mirror, and metrics SQLite DBs | Never touched (protected) | https://support.google.com/drive/answer/2565956 |
| ~/Library/Application Support/Google/DriveFS/<account_id>/my-drive | Symlink to ~/Library/CloudStorage/GoogleDrive-<email>/My Drive | Never touched (protected) | Verified on disk: ls -la ~/Library/Application\ Support/Google/DriveFS/<account_id>/ |
| ~/Library/Application Support/Google/DriveFS/<account_id>/local_folders | Local folder sync configuration | Never touched | Verified on disk: ls -la ~/Library/Application\ Support/Google/DriveFS/<account_id>/ |

## Other macOS Library locations

| Path | Purpose | Tool action | Source |
| :--- | :--- | :--- | :--- |
| ~/Library/Caches/ | Checked for Google/DriveFS caches; none present | N/A (not present) | Verified on disk: ls -la ~/Library/Caches/ |
| ~/Library/Containers/com.google.drivefs.* | Sandboxed helper/extension containers (28-36 KB each) | Never touched | Verified on disk: du -sh ~/Library/Containers/com.google.drivefs* |
| ~/Library/Group Containers/EQHXZ8M8AV.group.com.google.drivefs/fp/Logs/ | File Provider extension logs | Option 2 moves contents to Trash when Drive is quit | Verified on disk: find ~/Library/Group\ Containers/EQHXZ8M8AV.group.com.google.drivefs -maxdepth 3 |
| ~/Library/Group Containers/EQHXZ8M8AV.group.com.google.drivefs/fp/gdrive-<account_id>/working_set.db | File Provider working set SQLite DB | Never touched (protected) | Verified on disk |
| ~/Library/Application Support/FileProvider/com.google.drivefs.fpext/ | System File Provider metadata (8 KB) | Never touched | Verified on disk: du -sh ~/Library/Application\ Support/FileProvider/com.google.drivefs.fpext |
| ~/Library/Logs/ | Checked for Google/DriveFS logs; none present | N/A (not present) | Verified on disk: ls -la ~/Library/Logs/ |
