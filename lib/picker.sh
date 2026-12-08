#!/bin/bash
# Reusable checklist picker for gdrive_fixer (bash 3.2 compatible).

gdf_human_size() {
  local bytes="${1:-0}"
  if [ "$bytes" -ge 1073741824 ]; then
    awk -v b="$bytes" 'BEGIN { printf "%.2f GB", b / 1073741824 }'
  elif [ "$bytes" -ge 1048576 ]; then
    awk -v b="$bytes" 'BEGIN { printf "%.1f MB", b / 1048576 }'
  elif [ "$bytes" -ge 1024 ]; then
    awk -v b="$bytes" 'BEGIN { printf "%.1f KB", b / 1024 }'
  else
    printf '%d B' "$bytes"
  fi
}

_gdf_parse_item_field() {
  local item="$1"
  local field_num="$2"
  printf '%s\n' "$item" | awk -F'|' -v n="$field_num" '{ print $n }'
}

_gdf_is_uint() {
  case "$1" in
    '' | *[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

_gdf_toggle_index() {
  local idx="$1"
  local count="$2"
  shift 2
  if [ "$idx" -lt 1 ] || [ "$idx" -gt "$count" ]; then
    return 0
  fi
  local arr_idx=$((idx - 1))
  if [ "${_GDF_SEL[$arr_idx]}" = "1" ]; then
    _GDF_SEL[arr_idx]="0"
  else
    _GDF_SEL[arr_idx]="1"
  fi
}

# gdf_pick_items <title> <default_checked(0|1)> <item...>
# Each item: id|name|size_bytes|extra|expandable_path
# Outputs selected item IDs (one per line) on stdout. Returns 1 on cancel/no.
gdf_pick_items() {
  local title="$1"
  local default_sel="$2"
  shift 2

  if [ "$#" -eq 0 ]; then
    printf 'No items found.\n' >&2
    return 1
  fi

  local -a items
  items=("$@")
  local total="${#items[@]}"
  local page_size="${GDF_PICKER_PAGE_SIZE:-20}"
  if ! _gdf_is_uint "$page_size" || [ "$page_size" -lt 1 ]; then
    page_size=20
  fi

  _GDF_SEL=()
  local i
  for ((i = 0; i < total; i++)); do
    local item_def
    item_def="$(_gdf_parse_item_field "${items[$i]}" 6)"
    if [ "$item_def" = "0" ] || [ "$item_def" = "1" ]; then
      _GDF_SEL+=("$item_def")
    else
      _GDF_SEL+=("$default_sel")
    fi
  done

  local filter=""
  local page=1

  while true; do
    # Build filtered index list (0-based indices into items)
    local -a visible=()
    for ((i = 0; i < total; i++)); do
      if [ -z "$filter" ]; then
        visible+=("$i")
      else
        local name extra
        name="$(_gdf_parse_item_field "${items[$i]}" 2)"
        extra="$(_gdf_parse_item_field "${items[$i]}" 4)"
        if printf '%s %s\n' "$name" "$extra" | grep -Fqi "$filter"; then
          visible+=("$i")
        fi
      fi
    done

    local vis_count="${#visible[@]}"
    local total_pages=1
    if [ "$vis_count" -gt 0 ]; then
      total_pages=$(((vis_count + page_size - 1) / page_size))
    fi
    if [ "$page" -gt "$total_pages" ]; then
      page=1
    fi

    local start_pos=$(((page - 1) * page_size))
    local end_pos=$((start_pos + page_size - 1))
    if [ "$end_pos" -ge "$vis_count" ]; then
      end_pos=$((vis_count - 1))
    fi

    printf '\n=== %s ===\n' "$title" >&2
    if [ -n "$filter" ]; then
      printf 'Filter: "%s" (%d/%d shown)\n' "$filter" "$vis_count" "$total" >&2
    fi

    if [ "$vis_count" -eq 0 ]; then
      printf '  (no matching items)\n' >&2
    else
      local v
      for ((v = start_pos; v <= end_pos; v++)); do
        local idx="${visible[$v]}"
        local num=$((idx + 1))
        local mark=" "
        if [ "${_GDF_SEL[$idx]}" = "1" ]; then
          mark="x"
        fi
        local name size_b size_h extra exp_path
        name="$(_gdf_parse_item_field "${items[$idx]}" 2)"
        size_b="$(_gdf_parse_item_field "${items[$idx]}" 3)"
        extra="$(_gdf_parse_item_field "${items[$idx]}" 4)"
        exp_path="$(_gdf_parse_item_field "${items[$idx]}" 5)"
        size_h="$(gdf_human_size "$size_b")"
        if [ -n "$exp_path" ]; then
          printf '  [%s] %3d) %s (%s) %s [folder - E %d to expand]\n' "$mark" "$num" "$name" "$size_h" "$extra" "$num" >&2
        elif [ -n "$extra" ]; then
          printf '  [%s] %3d) %s (%s) %s\n' "$mark" "$num" "$name" "$size_h" "$extra" >&2
        else
          printf '  [%s] %3d) %s (%s)\n' "$mark" "$num" "$name" "$size_h" >&2
        fi
      done
    fi

    # Summary of current selection
    local sel_count=0
    local sel_bytes=0
    for ((i = 0; i < total; i++)); do
      if [ "${_GDF_SEL[$i]}" = "1" ]; then
        sel_count=$((sel_count + 1))
        local sb
        sb="$(_gdf_parse_item_field "${items[$i]}" 3)"
        if _gdf_is_uint "$sb"; then
          sel_bytes=$((sel_bytes + sb))
        fi
      fi
    done

    printf 'Page %d/%d | Selected: %d/%d (%s)\n' \
      "$page" "$total_pages" "$sel_count" "$total" "$(gdf_human_size "$sel_bytes")" >&2
    printf 'Commands: A=select all  N=none  number/range=toggle  F=filter  P=page  E num=expand  G or Enter=continue  Q=back: ' >&2

    local cmd=""
    if ! IFS= read -r cmd; then
      return 1
    fi

    # Trim leading/trailing spaces
    cmd="$(printf '%s' "$cmd" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"

    case "$cmd" in
      '' | g | G)
        if [ "$sel_count" -eq 0 ]; then
          printf 'Nothing selected.\n' >&2
          return 1
        fi
        printf 'Selected %d item(s), total %s. Proceed? (y/N): ' "$sel_count" "$(gdf_human_size "$sel_bytes")" >&2
        local confirm=""
        if ! IFS= read -r confirm; then
          return 1
        fi
        case "$confirm" in
          y | Y | yes | YES)
            for ((i = 0; i < total; i++)); do
              if [ "${_GDF_SEL[$i]}" = "1" ]; then
                _gdf_parse_item_field "${items[$i]}" 1
              fi
            done
            return 0
            ;;
          *)
            printf 'Cancelled.\n' >&2
            return 1
            ;;
        esac
        ;;
      q | Q)
        return 1
        ;;
      a | A)
        local v all_already=1
        for ((v = 0; v < vis_count; v++)); do
          if [ "${_GDF_SEL[${visible[$v]}]}" != "1" ]; then
            all_already=0
            break
          fi
        done
        if [ "$vis_count" -gt 0 ] && [ "$all_already" -eq 1 ]; then
          printf 'All items already selected. Press Enter or G to continue.\n' >&2
        else
          for ((v = 0; v < vis_count; v++)); do
            _GDF_SEL[${visible[$v]}]="1"
          done
        fi
        ;;
      n | N)
        local v
        for ((v = 0; v < vis_count; v++)); do
          _GDF_SEL[${visible[$v]}]="0"
        done
        ;;
      f | F)
        printf 'Filter text (empty to clear): ' >&2
        IFS= read -r filter || filter=""
        page=1
        ;;
      p | P | next | NEXT)
        page=$((page + 1))
        if [ "$page" -gt "$total_pages" ]; then
          page=1
        fi
        ;;
      e\ * | E\ *)
        local exp_num="${cmd#? }"
        if _gdf_is_uint "$exp_num" && [ "$exp_num" -ge 1 ] && [ "$exp_num" -le "$total" ]; then
          local exp_idx=$((exp_num - 1))
          local exp_target
          exp_target="$(_gdf_parse_item_field "${items[$exp_idx]}" 5)"
          if [ -n "$exp_target" ] && [ -n "${GDF_PICKER_EXPAND_FN:-}" ]; then
            local expanded_lines
            if expanded_lines="$("$GDF_PICKER_EXPAND_FN" "$exp_target")" && [ -n "$expanded_lines" ]; then
              local -a new_items=()
              local -a new_sel=()
              for ((i = 0; i < total; i++)); do
                if [ "$i" -eq "$exp_idx" ]; then
                  while IFS= read -r line; do
                    [ -n "$line" ] || continue
                    new_items+=("$line")
                    new_sel+=("${_GDF_SEL[$exp_idx]}")
                  done <<<"$expanded_lines"
                else
                  new_items+=("${items[$i]}")
                  new_sel+=("${_GDF_SEL[$i]}")
                fi
              done
              items=("${new_items[@]}")
              _GDF_SEL=("${new_sel[@]}")
              total="${#items[@]}"
            else
              printf 'No expandable child items found.\n' >&2
            fi
          else
            printf 'Item %s is not expandable.\n' "$exp_num" >&2
          fi
        else
          printf 'Invalid item number for expand: %s\n' "$exp_num" >&2
        fi
        ;;
      *)
        if printf '%s\n' "$cmd" | grep -Eq '^[0-9]+-[0-9]+$'; then
          local r_start="${cmd%-*}"
          local r_end="${cmd#*-}"
          if [ "$r_start" -le "$r_end" ]; then
            local k
            for ((k = r_start; k <= r_end; k++)); do
              _gdf_toggle_index "$k" "$total"
            done
          fi
        elif printf '%s\n' "$cmd" | grep -Eq '^[0-9]+(,[0-9]+)*$'; then
          local old_ifs="$IFS"
          IFS=','
          local part
          for part in $cmd; do
            _gdf_toggle_index "$part" "$total"
          done
          IFS="$old_ifs"
        else
          printf 'Unknown command: %s\n' "$cmd" >&2
        fi
        ;;
    esac
  done
}
