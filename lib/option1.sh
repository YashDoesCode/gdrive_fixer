#!/bin/bash
# Option 1: Evict local copies of downloaded / Available offline Drive files (bash 3.2 compatible).
# Never runs rm, mv, cp, or Trash inside CloudStorage.

_gdf_local_bytes() {
  local path="$1"
  if [ ! -e "$path" ]; then
    printf '0\n'
    return 0
  fi
  if [ -d "$path" ]; then
    local kb
    kb="$(du -sk "$path" 2>/dev/null | awk '{print $1}')"
    printf '%d\n' $((${kb:-0} * 1024))
    return 0
  fi
  local blocks size_b
  blocks="$(stat -f '%b' "$path" 2>/dev/null || printf '0')"
  size_b="$(stat -f '%z' "$path" 2>/dev/null || printf '0')"
  if [ "$blocks" -gt 0 ] 2>/dev/null; then
    local blk_bytes=$((blocks * 512))
    if [ "$blk_bytes" -gt "$size_b" ] 2>/dev/null; then
      printf '%d\n' "$size_b"
    else
      printf '%d\n' "$blk_bytes"
    fi
  else
    printf '0\n'
  fi
}

_gdf_is_dataless() {
  local path="$1"
  local flags
  flags="$(stat -f '%Sf' "$path" 2>/dev/null || true)"
  case "$flags" in
    *dataless*) return 0 ;;
    *) return 1 ;;
  esac
}

_gdf_is_pinned() {
  local path="$1"
  local out=""
  if [ -n "${GDF_EVAL_CMD:-}" ]; then
    out="$("$GDF_EVAL_CMD" "$path" 2>/dev/null || true)"
  else
    out="$(fileproviderctl evaluate "$path" 2>/dev/null || true)"
  fi
  if grep -Eq 'isKeepDownloaded[[:space:]]*=[[:space:]]*1' <<<"$out"; then
    return 0
  fi
  return 1
}

# Hard denylist + exact allowlist for Finder menu item titles.
_gdf_validate_menu_title() {
  local title="$1"

  # Hard denylist: never click any item containing these words (case-insensitive)
  if grep -Eqi '(^|[^a-zA-Z])(trash|delete|move|rename|duplicate|compress)([^a-zA-Z]|$)' <<<"$title"; then
    return 1
  fi

  # Exact allowlist only
  case "$title" in
    "Remove Download" | "Online only")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

_gdf_check_accessibility() {
  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    return 0
  fi
  if [ -n "${GDF_ACCESSIBILITY_CHECK_CMD:-}" ]; then
    "$GDF_ACCESSIBILITY_CHECK_CMD" >/dev/null 2>&1
    return $?
  fi
  local ui_ok=""
  ui_ok="$(osascript -e 'tell application "System Events" to get UI elements enabled' 2>/dev/null || printf 'false')"
  [ "$ui_ok" = "true" ]
}

_gdf_read_finder_file_menu() {
  local path="$1"
  if [ -n "${GDF_FINDER_MENU_CMD:-}" ]; then
    "$GDF_FINDER_MENU_CMD" "$path"
    return $?
  fi
  osascript -e 'on run argv' \
    -e 'set p to POSIX file (item 1 of argv)' \
    -e 'tell application "Finder"' \
    -e 'activate' \
    -e 'select p' \
    -e 'end tell' \
    -e 'tell application "System Events" to tell process "Finder"' \
    -e 'set itemNames to name of every menu item of menu "File" of menu bar 1' \
    -e 'if exists menu "Offline access" of menu item "Offline access" of menu "File" of menu bar 1 then' \
    -e 'set subNames to name of every menu item of menu "Offline access" of menu item "Offline access" of menu "File" of menu bar 1' \
    -e 'set itemNames to itemNames & subNames' \
    -e 'end if' \
    -e 'set outText to ""' \
    -e 'repeat with n in itemNames' \
    -e 'if n is not missing value then set outText to outText & (n as text) & linefeed' \
    -e 'end repeat' \
    -e 'return outText' \
    -e 'end tell' \
    -e 'end run' "$path" 2>/dev/null
}

_gdf_click_allowed_finder_item() {
  local path="$1"
  local wanted_title="$2"

  if ! _gdf_validate_menu_title "$wanted_title"; then
    gdf_log "SAFETY BLOCK: refused menu title: $wanted_title"
    return 2
  fi

  local menu_titles
  if ! menu_titles="$(_gdf_read_finder_file_menu "$path")"; then
    printf 'could not read Finder menu items\n'
    return 1
  fi

  local found_exact=""
  local line
  while IFS= read -r line; do
    if [ "$line" = "$wanted_title" ] && _gdf_validate_menu_title "$line"; then
      found_exact="$line"
      break
    fi
  done <<<"$menu_titles"

  if [ -z "$found_exact" ]; then
    printf 'allowed menu item "%s" not present in Finder menu\n' "$wanted_title"
    return 1
  fi

  osascript -e 'on run argv' \
    -e 'set p to POSIX file (item 1 of argv)' \
    -e 'set targetTitle to item 2 of argv' \
    -e 'if targetTitle is not "Remove Download" and targetTitle is not "Online only" then error "Disallowed menu title"' \
    -e 'tell application "Finder"' \
    -e 'activate' \
    -e 'select p' \
    -e 'end tell' \
    -e 'tell application "System Events" to tell process "Finder"' \
    -e 'if targetTitle is "Online only" and exists menu item "Online only" of menu "Offline access" of menu item "Offline access" of menu "File" of menu bar 1 then' \
    -e 'click menu item "Online only" of menu "Offline access" of menu item "Offline access" of menu "File" of menu bar 1' \
    -e 'else if exists menu item targetTitle of menu "File" of menu bar 1 then' \
    -e 'click menu item targetTitle of menu "File" of menu bar 1' \
    -e 'else' \
    -e 'error "Allowed menu item disappeared"' \
    -e 'end if' \
    -e 'end tell' \
    -e 'end run' "$path" "$found_exact" >/dev/null
}

_gdf_turn_off_offline() {
  local path="$1"
  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    gdf_log "[DRY-RUN] Would turn off Available offline locally: $path"
    return 0
  fi
  if [ -n "${GDF_OFFLINE_OFF_CMD:-}" ]; then
    "$GDF_OFFLINE_OFF_CMD" "$path"
    return $?
  fi
  _gdf_click_allowed_finder_item "$path" "Online only"
}

_gdf_evict_local_copy() {
  local path="$1"
  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    gdf_log "[DRY-RUN] Would evict local copy: $path"
    return 0
  fi
  if [ -n "${GDF_EVICT_CMD:-}" ]; then
    "$GDF_EVICT_CMD" "$path"
    return $?
  fi
  _gdf_click_allowed_finder_item "$path" "Remove Download"
}

_gdf_verify_evicted() {
  local target="$1"
  if [ -n "${GDF_VERIFY_EVICT_CMD:-}" ]; then
    "$GDF_VERIFY_EVICT_CMD" "$target"
    return $?
  fi
  if [ ! -e "$target" ]; then
    return 1
  fi
  if [ -n "${GDF_EVICT_CMD:-}" ]; then
    return 0
  fi
  if [ -f "$target" ] && ! _gdf_is_dataless "$target"; then
    return 1
  fi
  return 0
}

_gdf_process_one_cloud_item() {
  local target="$1"
  local bname
  bname="$(basename "$target")"

  if [ ! -e "$target" ]; then
    printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped (item missing)"
    gdf_log "Skipped (missing): $target"
    return 0
  fi
  if [ ! -O "$target" ]; then
    printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped (not owned by user)"
    gdf_log "Skipped (not owned): $target"
    return 0
  fi

  local before_bytes
  before_bytes="$(_gdf_local_bytes "$target")"

  if _gdf_is_pinned "$target"; then
    local off_err=""
    if ! off_err="$(_gdf_turn_off_offline "$target" 2>&1)"; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped ($off_err)"
      gdf_log "Skipped offline-off: $target ($off_err)"
      return 0
    fi
  elif [ -d "$target" ] && [ "${GDF_DRY_RUN:-0}" != "1" ] && [ -n "${GDF_OFFLINE_OFF_CMD:-}" ]; then
    local child pinned_failed=0
    while IFS= read -r -d '' child; do
      if _gdf_is_pinned "$child"; then
        if ! _gdf_turn_off_offline "$child"; then
          pinned_failed=1
          break
        fi
      fi
    done < <(find "$target" -type f -print0 2>/dev/null)
    if [ "$pinned_failed" -eq 1 ]; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped (could not turn off Available offline)"
      gdf_log "Skipped offline-off inside folder: $target"
      return 0
    fi
  fi

  local evict_err=""
  if ! evict_err="$(_gdf_evict_local_copy "$target" 2>&1)"; then
    printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped ($evict_err)"
    gdf_log "Skipped evict: $target ($evict_err)"
    return 0
  fi

  if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
    printf '%-40s | %-12s | %s\n' "$bname" "$(gdf_human_size "$before_bytes")" "dry-run (would remove from Mac)"
    return 0
  fi

  if ! _gdf_verify_evicted "$target"; then
    printf '%-40s | %-12s | %s\n' "$bname" "0 B" "FAILED verification (not cloud-only or missing)"
    printf 'Stopped: post-eviction verification failed for %s. Remaining items were not processed.\n' "$target"
    gdf_log "STOPPED: verification failed for $target"
    return 1
  fi

  printf '%-40s | %-12s | %s\n' "$bname" "$(gdf_human_size "$before_bytes")" "removed from this Mac"
  gdf_log "Evicted: $target ($before_bytes bytes)"
  return 0
}

gdf_expand_cloud_folder() {
  local folder="$1"
  [ -d "$folder" ] || return 1

  local entry
  while IFS= read -r -d '' entry; do
    local bname
    bname="$(basename "$entry")"
    case "$bname" in
      .DS_Store | .Trash | .Encrypted | .shortcut-targets-by-id) continue ;;
    esac
    local pinned=0
    local extra="[downloaded]"
    if _gdf_is_pinned "$entry"; then
      pinned=1
      extra="[Available offline]"
    fi
    local bytes
    bytes="$(_gdf_local_bytes "$entry")"
    if [ "$bytes" -eq 0 ] && [ "$pinned" -eq 0 ]; then
      continue
    fi
    local exp=""
    if [ -d "$entry" ]; then
      exp="$entry"
    fi
    printf '%s|%s|%s|%s|%s\n' "$entry" "$bname" "$bytes" "$extra" "$exp"
  done < <(find "$folder" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
}

gdf_run_test_one() {
  local target="$1"
  local cloud_root="${GDF_CLOUDSTORAGE_ROOT:-$HOME/Library/CloudStorage}"

  case "$target" in
    "$cloud_root"/GoogleDrive-*) ;;
    *)
      printf 'Error: --test-one path must be inside %s/GoogleDrive-*\n' "$cloud_root" >&2
      return 2
      ;;
  esac

  if [ ! -e "$target" ]; then
    printf 'Error: target does not exist: %s\n' "$target" >&2
    return 2
  fi

  if ! _gdf_check_accessibility; then
    printf 'Accessibility permission is required.\n'
    printf 'Grant it in: System Settings > Privacy & Security > Accessibility > Terminal\n'
    return 1
  fi

  local size_h
  size_h="$(gdf_human_size "$(_gdf_local_bytes "$target")")"
  printf 'Test-one target: %s (%s)\n' "$target" "$size_h"
  printf 'Remove local copy of this single item? (y/N): '
  local confirm=""
  if ! IFS= read -r confirm; then
    return 1
  fi
  case "$confirm" in
    y | Y | yes | YES) ;;
    *)
      printf 'Cancelled.\n'
      return 0
      ;;
  esac

  local free_before
  free_before="$(df -h / | awk 'NR==2 {print $4}')"
  printf '\n%-40s | %-12s | %s\n' "Item" "Space Freed" "Status"
  printf '%s\n' "--------------------------------------------------------------------------------"
  _gdf_process_one_cloud_item "$target" || true
  local free_after
  free_after="$(df -h / | awk 'NR==2 {print $4}')"
  printf '\nFree disk space before: %s | after: %s\n' "$free_before" "$free_after"
}

gdf_run_option1() {
  local cloud_root="${GDF_CLOUDSTORAGE_ROOT:-$HOME/Library/CloudStorage}"

  if [ ! -d "$cloud_root" ]; then
    printf 'CloudStorage folder not found: %s\n' "$cloud_root"
    return 0
  fi

  if ! _gdf_check_accessibility; then
    printf 'Accessibility permission is required before running Option 1.\n'
    printf 'Grant it in: System Settings > Privacy & Security > Accessibility > Terminal\n'
    gdf_log "Aborted Option 1: Accessibility permission missing"
    return 0
  fi

  local free_before
  free_before="$(df -h / | awk 'NR==2 {print $4}')"

  printf 'Scanning %s for downloaded / Available offline items...\n' "$cloud_root"

  local -a picker_items=()
  local mount_dir
  while IFS= read -r -d '' mount_dir; do
    local mount_name
    mount_name="$(basename "$mount_dir")"
    local account_label="${mount_name#GoogleDrive-}"
    local scan_root="$mount_dir/My Drive"
    [ -d "$scan_root" ] || scan_root="$mount_dir"

    local entry
    while IFS= read -r -d '' entry; do
      local bname
      bname="$(basename "$entry")"
      case "$bname" in
        .DS_Store | .Trash | .Encrypted | .shortcut-targets-by-id) continue ;;
      esac

      local pinned=0
      if _gdf_is_pinned "$entry"; then
        pinned=1
      fi

      local bytes=0
      if [ -d "$entry" ]; then
        if [ -z "$(find "$entry" -type f -not -flags +dataless -not -name '.DS_Store' -print -quit 2>/dev/null)" ] && [ "$pinned" -eq 0 ]; then
          continue
        fi
        bytes="$(_gdf_local_bytes "$entry")"
      else
        if _gdf_is_dataless "$entry" && [ "$pinned" -eq 0 ]; then
          continue
        fi
        bytes="$(_gdf_local_bytes "$entry")"
      fi

      if [ "$bytes" -eq 0 ] && [ "$pinned" -eq 0 ]; then
        continue
      fi

      local status_tag="downloaded"
      if [ "$pinned" -eq 1 ]; then
        status_tag="Available offline"
      fi
      local exp=""
      if [ -d "$entry" ]; then
        exp="$entry"
      fi

      picker_items+=("${entry}|${bname}|${bytes}|[${account_label} - ${status_tag}]|${exp}")
    done < <(find "$scan_root" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  done < <(find "$cloud_root" -mindepth 1 -maxdepth 1 -type d -name 'GoogleDrive-*' -print0 2>/dev/null)

  if [ "${#picker_items[@]}" -eq 0 ]; then
    printf 'No downloaded or Available offline items found.\n'
    return 0
  fi

  local selected_raw=""
  if ! selected_raw="$(GDF_PICKER_EXPAND_FN="gdf_expand_cloud_folder" gdf_pick_items "Option 1: Downloaded / Available offline Drive items" "0" "${picker_items[@]}")"; then
    return 0
  fi

  printf '\n%-40s | %-12s | %s\n' "Item" "Space Freed" "Status"
  printf '%s\n' "--------------------------------------------------------------------------------"

  local target
  while IFS= read -r target; do
    [ -n "$target" ] || continue
    if ! _gdf_process_one_cloud_item "$target"; then
      break
    fi
  done <<<"$selected_raw"

  local free_after
  free_after="$(df -h / | awk 'NR==2 {print $4}')"
  printf '\nFree disk space before: %s | after: %s\n' "$free_before" "$free_after"
}
