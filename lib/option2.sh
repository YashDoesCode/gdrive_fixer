#!/bin/bash
# Option 2: Move DriveFS local leftovers to the macOS Trash (bash 3.2 compatible).

_gdf_dir_size_bytes() {
  local dir="$1"
  if [ ! -e "$dir" ]; then
    printf '0\n'
    return 0
  fi
  local kb
  kb="$(du -sk "$dir" 2>/dev/null | awk '{print $1}')"
  if [ -z "$kb" ]; then
    printf '0\n'
  else
    printf '%d\n' $((kb * 1024))
  fi
}

_gdf_is_protected_drivefs_item() {
  local base_name
  base_name="$(basename "$1")"
  case "$base_name" in
    *.db | *.db-shm | *.db-wal | *_sqlite_db | *_sqlite.db*)
      return 0
      ;;
    pid.txt | SingleInstance.lock | flags_fetched | server_feature_flags | cello_assert_history | Resources | canceled_upload_migrated | my-drive | local_folders | .DS_Store)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

_gdf_is_drive_running() {
  if [ -n "${GDF_PGREP_DRIVE_CMD:-}" ]; then
    "$GDF_PGREP_DRIVE_CMD" >/dev/null 2>&1
    return $?
  fi
  pgrep -x "Google Drive" >/dev/null 2>&1
}

_gdf_quit_drive() {
  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    gdf_log "[DRY-RUN] Would quit Google Drive and verify exit."
    printf '[DRY-RUN] Would quit Google Drive and verify exit.\n'
    return 0
  fi

  if ! _gdf_is_drive_running; then
    return 0
  fi

  printf 'Google Drive is running. Quit Google Drive before cleaning DriveFS? (y/N): '
  local ans=""
  if ! IFS= read -r ans; then
    return 1
  fi
  case "$ans" in
    y | Y | yes | YES) ;;
    *)
      printf 'Aborted: Google Drive must be quit first.\n'
      return 1
      ;;
  esac

  gdf_log "Quitting Google Drive..."
  if [ -n "${GDF_QUIT_DRIVE_CMD:-}" ]; then
    "$GDF_QUIT_DRIVE_CMD"
  else
    osascript -e 'tell application "Google Drive" to quit' >/dev/null 2>&1 || true
  fi

  local tries=0
  while _gdf_is_drive_running && [ "$tries" -lt 10 ]; do
    sleep 1
    tries=$((tries + 1))
  done

  if _gdf_is_drive_running; then
    gdf_log "ERROR: Google Drive did not exit cleanly."
    printf 'Google Drive did not exit cleanly. Returning to menu.\n'
    return 1
  fi

  gdf_log "Google Drive exited cleanly."
  return 0
}

_gdf_restart_drive() {
  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    gdf_log "[DRY-RUN] Would restart Google Drive."
    printf '[DRY-RUN] Would restart Google Drive.\n'
    return 0
  fi

  gdf_log "Restarting Google Drive..."
  if [ -n "${GDF_OPEN_DRIVE_CMD:-}" ]; then
    "$GDF_OPEN_DRIVE_CMD" -a "Google Drive"
  else
    open -a "Google Drive" >/dev/null 2>&1 || true
  fi
}

_gdf_trash_item() {
  local target="$1"
  local cloud_root="${GDF_CLOUDSTORAGE_ROOT:-$HOME/Library/CloudStorage}"

  # Hard safety guard: never trash anything inside CloudStorage
  case "$target" in
    "$cloud_root"/* | */Library/CloudStorage/*)
      gdf_log "SAFETY BLOCK: refused to trash CloudStorage path: $target"
      return 2
      ;;
  esac

  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    gdf_log "[DRY-RUN] Would move to Trash: $target"
    return 0
  fi

  if [ -n "${GDF_TRASH_CMD:-}" ]; then
    "$GDF_TRASH_CMD" "$target"
    return $?
  fi

  osascript -e 'on run argv' \
    -e 'tell application "Finder" to delete POSIX file (item 1 of argv)' \
    -e 'end run' "$target" >/dev/null 2>&1
}

_gdf_collect_category_items() {
  local cat_dir="$1"
  local skip_current_log="${2:-0}"

  [ -d "$cat_dir" ] || return 0

  local entry
  while IFS= read -r -d '' entry; do
    if _gdf_is_protected_drivefs_item "$entry"; then
      continue
    fi
    if [ "$skip_current_log" = "1" ]; then
      local bname
      bname="$(basename "$entry")"
      case "$bname" in
        drive_fs.txt | finder_ext.txt | file_provider_ext.txt)
          continue
          ;;
      esac
    fi
    printf '%s\0' "$entry"
  done < <(find "$cat_dir" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
}

gdf_run_option2() {
  local drivefs_root="${GDF_DRIVEFS_ROOT:-$HOME/Library/Application Support/Google/DriveFS}"
  local group_root="${GDF_GROUP_CONTAINER_ROOT:-$HOME/Library/Group Containers/EQHXZ8M8AV.group.com.google.drivefs}"

  if [ ! -d "$drivefs_root" ]; then
    printf 'DriveFS folder not found: %s\n' "$drivefs_root"
    return 0
  fi

  if ! _gdf_quit_drive; then
    return 0
  fi

  # Build verified disposable categories
  local -a cat_ids=()
  local -a cat_labels=()
  local -a cat_dirs=()
  local -a cat_skip_cur=()
  local -a cat_defaults=()

  if [ -d "$drivefs_root/Crashpad" ]; then
    cat_ids+=("crashpad")
    cat_labels+=("Crashpad crash reports")
    cat_dirs+=("$drivefs_root/Crashpad")
    cat_skip_cur+=("0")
    cat_defaults+=("1")
  fi
  if [ -d "$drivefs_root/Logs" ]; then
    cat_ids+=("logs")
    cat_labels+=("DriveFS Logs (except active log)")
    cat_dirs+=("$drivefs_root/Logs")
    cat_skip_cur+=("1")
    cat_defaults+=("1")
  fi
  if [ -d "$drivefs_root/canceled_uploads" ]; then
    cat_ids+=("canceled_uploads")
    cat_labels+=("Cancelled uploads (unticked by default)")
    cat_dirs+=("$drivefs_root/canceled_uploads")
    cat_skip_cur+=("0")
    cat_defaults+=("0")
  fi
  if [ -d "$drivefs_root/lost_and_found" ]; then
    cat_ids+=("lost_and_found")
    cat_labels+=("Lost and found (unticked by default)")
    cat_dirs+=("$drivefs_root/lost_and_found")
    cat_skip_cur+=("0")
    cat_defaults+=("0")
  fi
  if [ -d "$group_root/fp/Logs" ]; then
    cat_ids+=("fp_logs")
    cat_labels+=("File Provider extension logs")
    cat_dirs+=("$group_root/fp/Logs")
    cat_skip_cur+=("1")
    cat_defaults+=("1")
  fi

  # Account-level disposable caches (never the account folder as a whole)
  local acc_dir
  while IFS= read -r -d '' acc_dir; do
    local acc_name
    acc_name="$(basename "$acc_dir")"
    if [ -d "$acc_dir/content_cache" ]; then
      cat_ids+=("content_cache_$acc_name")
      cat_labels+=("Account content_cache ($acc_name)")
      cat_dirs+=("$acc_dir/content_cache")
      cat_skip_cur+=("0")
      cat_defaults+=("1")
    fi
    if [ -d "$acc_dir/thumbnails_cache" ]; then
      cat_ids+=("thumbnails_cache_$acc_name")
      cat_labels+=("Account thumbnails_cache ($acc_name)")
      cat_dirs+=("$acc_dir/thumbnails_cache")
      cat_skip_cur+=("0")
      cat_defaults+=("1")
    fi
  done < <(find "$drivefs_root" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*' -print0 2>/dev/null)

  local -a picker_items=()
  local has_risky=0
  local idx
  for ((idx = 0; idx < ${#cat_ids[@]}; idx++)); do
    local c_dir="${cat_dirs[$idx]}"
    local c_skip="${cat_skip_cur[$idx]}"
    local c_def="${cat_defaults[$idx]}"
    local item_count=0
    local total_bytes=0
    local entry
    while IFS= read -r -d '' entry; do
      item_count=$((item_count + 1))
      local eb
      eb="$(_gdf_dir_size_bytes "$entry")"
      total_bytes=$((total_bytes + eb))
    done < <(_gdf_collect_category_items "$c_dir" "$c_skip")

    if [ "$item_count" -gt 0 ]; then
      if [ "${cat_ids[$idx]}" = "canceled_uploads" ] || [ "${cat_ids[$idx]}" = "lost_and_found" ]; then
        has_risky=1
      fi
      picker_items+=("${idx}|${cat_labels[$idx]} (${item_count} item(s))|${total_bytes}|||${c_def}")
    fi
  done

  if [ "${#picker_items[@]}" -eq 0 ]; then
    printf 'No DriveFS leftovers found to clean.\n'
    _gdf_restart_drive
    return 0
  fi

  if [ "$has_risky" -eq 1 ]; then
    printf 'Warning: canceled_uploads and lost_and_found may contain the only copy of a file you moved into Drive and then cancelled. Check the Trash before emptying.\n'
  fi

  local selected_raw=""
  if ! selected_raw="$(gdf_pick_items "Option 2: DriveFS local leftovers (moved to Trash)" "1" "${picker_items[@]}")"; then
    _gdf_restart_drive
    return 0
  fi

  printf '\n%-40s | %-6s | %-12s | %s\n' "Category" "Items" "Moved/Trash" "Skipped"
  printf '%s\n' "--------------------------------------------------------------------------------"

  local sel_idx
  while IFS= read -r sel_idx; do
    [ -n "$sel_idx" ] || continue
    local c_label="${cat_labels[$sel_idx]}"
    local c_dir="${cat_dirs[$sel_idx]}"
    local c_skip="${cat_skip_cur[$sel_idx]}"
    local moved_count=0
    local moved_bytes=0
    local skipped_msg="none"

    local entry
    while IFS= read -r -d '' entry; do
      if [ ! -O "$entry" ]; then
        skipped_msg="not owned by current user"
        gdf_log "Skipped (not owned): $entry"
        continue
      fi
      local eb
      eb="$(_gdf_dir_size_bytes "$entry")"
      if _gdf_trash_item "$entry"; then
        moved_count=$((moved_count + 1))
        moved_bytes=$((moved_bytes + eb))
        gdf_log "Trashed: $entry ($eb bytes)"
      else
        skipped_msg="trash failed"
        gdf_log "Failed to trash: $entry"
      fi
    done < <(_gdf_collect_category_items "$c_dir" "$c_skip")

    printf '%-40s | %-6d | %-12s | %s\n' \
      "$c_label" "$moved_count" "$(gdf_human_size "$moved_bytes")" "$skipped_msg"
  done <<<"$selected_raw"

  _gdf_restart_drive

  local trash_bytes=0
  if [ -d "$HOME/.Trash" ]; then
    trash_bytes="$(_gdf_dir_size_bytes "$HOME/.Trash")"
  fi
  printf '\nNote: Disk space is only freed once you empty the macOS Trash.\n'
  printf 'Current Trash size: %s\n' "$(gdf_human_size "$trash_bytes")"
}
