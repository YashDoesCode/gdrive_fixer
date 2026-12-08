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
  # Trigger Finder File/Contextual menu "Online only" via System Events UI automation
  osascript -e 'on run argv' \
    -e 'set p to POSIX file (item 1 of argv)' \
    -e 'tell application "Finder"' \
    -e 'activate' \
    -e 'select p' \
    -e 'end tell' \
    -e 'tell application "System Events" to tell process "Finder"' \
    -e 'if exists menu item "Online only" of menu "Offline access" of menu item "Offline access" of menu "File" of menu bar 1 then' \
    -e 'click menu item "Online only" of menu "Offline access" of menu item "Offline access" of menu "File" of menu bar 1' \
    -e 'else if exists menu item "Online only" of menu "File" of menu bar 1 then' \
    -e 'click menu item "Online only" of menu "File" of menu bar 1' \
    -e 'end if' \
    -e 'end tell' \
    -e 'end run' "$path" >/dev/null 2>&1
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
  # Trigger Finder "Remove Download" via System Events UI automation (requires Accessibility permission)
  osascript -e 'on run argv' \
    -e 'set p to POSIX file (item 1 of argv)' \
    -e 'tell application "Finder"' \
    -e 'activate' \
    -e 'select p' \
    -e 'end tell' \
    -e 'tell application "System Events" to tell process "Finder"' \
    -e 'if exists menu item "Remove Download" of menu "File" of menu bar 1 then' \
    -e 'click menu item "Remove Download" of menu "File" of menu bar 1' \
    -e 'else' \
    -e 'error "Remove Download menu item not available (check Accessibility permission or Drive status)"' \
    -e 'end if' \
    -e 'end tell' \
    -e 'end run' "$path"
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

gdf_run_option1() {
  local cloud_root="${GDF_CLOUDSTORAGE_ROOT:-$HOME/Library/CloudStorage}"

  if [ ! -d "$cloud_root" ]; then
    printf 'CloudStorage folder not found: %s\n' "$cloud_root"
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
    local bname
    bname="$(basename "$target")"

    if [ ! -e "$target" ]; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped (item missing)"
      gdf_log "Skipped (missing): $target"
      continue
    fi
    if [ ! -O "$target" ]; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "skipped (not owned by user)"
      gdf_log "Skipped (not owned): $target"
      continue
    fi

    local before_bytes
    before_bytes="$(_gdf_local_bytes "$target")"

    if _gdf_is_pinned "$target"; then
      if ! _gdf_turn_off_offline "$target"; then
        printf '%-40s | %-12s | %s\n' "$bname" "0 B" "failed (could not turn off Available offline)"
        gdf_log "Failed offline-off: $target"
        continue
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
        printf '%-40s | %-12s | %s\n' "$bname" "0 B" "failed (could not turn off Available offline)"
        gdf_log "Failed offline-off inside folder: $target"
        continue
      fi
    fi

    local evict_err=""
    if ! evict_err="$(_gdf_evict_local_copy "$target" 2>&1)"; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "failed ($evict_err)"
      gdf_log "Failed evict: $target ($evict_err)"
      continue
    fi

    if [ "${GDF_DRY_RUN:-0}" = "1" ]; then
      printf '%-40s | %-12s | %s\n' "$bname" "$(gdf_human_size "$before_bytes")" "dry-run (would remove from Mac)"
      continue
    fi

    if [ ! -e "$target" ]; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "warning (item no longer visible)"
      gdf_log "WARNING: item not visible after evict: $target"
      continue
    fi

    if [ -n "${GDF_EVICT_CMD:-}" ]; then
      printf '%-40s | %-12s | %s\n' "$bname" "$(gdf_human_size "$before_bytes")" "removed from this Mac"
      gdf_log "Evicted (stub): $target ($before_bytes bytes)"
    elif [ -f "$target" ] && ! _gdf_is_dataless "$target"; then
      printf '%-40s | %-12s | %s\n' "$bname" "0 B" "pending/failed (still downloaded locally)"
      gdf_log "Not yet dataless after evict: $target"
    else
      printf '%-40s | %-12s | %s\n' "$bname" "$(gdf_human_size "$before_bytes")" "removed from this Mac"
      gdf_log "Evicted: $target ($before_bytes bytes)"
    fi
  done <<<"$selected_raw"

  local free_after
  free_after="$(df -h / | awk 'NR==2 {print $4}')"
  printf '\nFree disk space before: %s | after: %s\n' "$free_before" "$free_after"
}
