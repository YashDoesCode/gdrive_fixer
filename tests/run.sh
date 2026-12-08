#!/bin/bash
# Test suite for gdrive_fixer (plain bash 3.2, no external dependencies).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

pass() {
  TESTS_RUN=$((TESTS_RUN + 1))
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf 'PASS: %s\n' "$1"
}

fail() {
  TESTS_RUN=$((TESTS_RUN + 1))
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf 'FAIL: %s\n' "$1" >&2
}

assert_file_exists() {
  if [ -e "$1" ]; then
    pass "$2"
  else
    fail "$2 (missing: $1)"
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if grep -Fq "$needle" <<<"$haystack"; then
    pass "$label"
  else
    fail "$label (expected to find: $needle)"
  fi
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if grep -Fq "$needle" <<<"$haystack"; then
    fail "$label (unexpectedly found: $needle)"
  else
    pass "$label"
  fi
}

setup_fake_env() {
  local base="$1"
  rm -rf "$base/drivefs" "$base/cloud" "$base/group" "$base/logs" "$base/calls"
  mkdir -p "$base/drivefs/Crashpad" \
    "$base/drivefs/Logs" \
    "$base/drivefs/canceled_uploads/acc1" \
    "$base/drivefs/lost_and_found/acc1" \
    "$base/drivefs/Resources" \
    "$base/drivefs/111111111111111111111/content_cache" \
    "$base/drivefs/111111111111111111111/thumbnails_cache" \
    "$base/group/fp/Logs" \
    "$base/cloud/GoogleDrive-user1@example.com/My Drive/Projects" \
    "$base/cloud/GoogleDrive-user2@example.com (08-12-26 8:09 PM)/My Drive" \
    "$base/logs" \
    "$base/calls"

  # Disposable DriveFS files
  printf 'crash' >"$base/drivefs/Crashpad/report.dmp"
  printf 'oldlog' >"$base/drivefs/Logs/drive_fs_2.txt"
  printf 'curlog' >"$base/drivefs/Logs/drive_fs.txt"
  printf 'cancel' >"$base/drivefs/canceled_uploads/acc1/big.bin"
  printf 'lost' >"$base/drivefs/lost_and_found/acc1/orphan.txt"
  printf 'cache' >"$base/drivefs/111111111111111111111/content_cache/chunk1"
  printf 'thumb' >"$base/drivefs/111111111111111111111/thumbnails_cache/t1"
  printf 'fplog' >"$base/group/fp/Logs/file_provider_ext_1.txt"

  # Protected DriveFS files
  printf 'db' >"$base/drivefs/root_preference_sqlite.db"
  printf 'shm' >"$base/drivefs/root_preference_sqlite.db-shm"
  printf 'wal' >"$base/drivefs/root_preference_sqlite.db-wal"
  printf 'exp' >"$base/drivefs/experiments.db"
  printf 'met' >"$base/drivefs/metrics_store_sqlite.db"
  printf '1234' >"$base/drivefs/pid.txt"
  : >"$base/drivefs/SingleInstance.lock"
  : >"$base/drivefs/flags_fetched"
  printf '{}' >"$base/drivefs/server_feature_flags"
  printf 'assert' >"$base/drivefs/cello_assert_history"
  printf 'res' >"$base/drivefs/Resources/icon.png"
  printf 'accdb' >"$base/drivefs/111111111111111111111/metadata_sqlite_db"

  # CloudStorage files (fake downloaded + pinned)
  printf 'video_bytes' >"$base/cloud/GoogleDrive-user1@example.com/My Drive/Projects/movie.mov"
  printf 'doc_bytes' >"$base/cloud/GoogleDrive-user2@example.com (08-12-26 8:09 PM)/My Drive/notes.pdf"

  # Stub commands
  cat >"$base/calls/trash_stub.sh" <<'EOF'
#!/bin/bash
printf 'TRASH:%s\n' "$1" >>"$GDF_TEST_CALLS_LOG"
EOF
  chmod +x "$base/calls/trash_stub.sh"

  cat >"$base/calls/evict_stub.sh" <<'EOF'
#!/bin/bash
printf 'EVICT:%s\n' "$1" >>"$GDF_TEST_CALLS_LOG"
EOF
  chmod +x "$base/calls/evict_stub.sh"

  cat >"$base/calls/offline_off_stub.sh" <<'EOF'
#!/bin/bash
printf 'OFFLINE_OFF:%s\n' "$1" >>"$GDF_TEST_CALLS_LOG"
EOF
  chmod +x "$base/calls/offline_off_stub.sh"

  cat >"$base/calls/eval_stub.sh" <<'EOF'
#!/bin/bash
case "$1" in
  *movie.mov*)
    printf 'isDownloaded = 1;\nisKeepDownloaded = 1;\n'
    ;;
  *)
    printf 'isDownloaded = 1;\nisKeepDownloaded = 0;\n'
    ;;
esac
EOF
  chmod +x "$base/calls/eval_stub.sh"

  cat >"$base/calls/quit_stub.sh" <<'EOF'
#!/bin/bash
printf 'QUIT_DRIVE\n' >>"$GDF_TEST_CALLS_LOG"
EOF
  chmod +x "$base/calls/quit_stub.sh"

  cat >"$base/calls/pgrep_stub.sh" <<'EOF'
#!/bin/bash
# Return 1 (not running) so quit check succeeds
exit 1
EOF
  chmod +x "$base/calls/pgrep_stub.sh"

  cat >"$base/calls/open_stub.sh" <<'EOF'
#!/bin/bash
printf 'OPEN_DRIVE:%s\n' "$*" >>"$GDF_TEST_CALLS_LOG"
EOF
  chmod +x "$base/calls/open_stub.sh"

  : >"$base/calls/log.txt"
}

test_picker_commands() {
  local picker="$REPO_ROOT/lib/picker.sh"
  if [ ! -f "$picker" ]; then
    fail "picker.sh exists"
    return
  fi

  # shellcheck source=/dev/null
  source "$picker"

  local items=(
    "alpha|100|0|acc1|0"
    "beta|200|0|acc1|0"
    "gamma|300|0|acc1|0"
    "delta|400|0|acc1|0"
    "epsilon|500|0|acc1|0"
  )

  # Test A (select all), then 2,4 (toggle off 2 and 4), then Enter, then y
  local out=""
  if out="$(printf 'A\n2,4\n\ny\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "0" "${items[@]}" 2>/dev/null)"; then
    assert_contains "$out" "alpha" "picker selects item 1 after A and 2,4"
    assert_not_contains "$out" "beta" "picker deselects item 2 after 2,4"
    assert_contains "$out" "gamma" "picker keeps item 3"
    assert_not_contains "$out" "delta" "picker deselects item 4 after 2,4"
  else
    fail "picker A + 2,4 + y"
  fi

  # Test N (none), then range 2-4, then Enter, then y
  if out="$(printf 'N\n2-4\n\ny\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "1" "${items[@]}" 2>/dev/null)"; then
    assert_not_contains "$out" "alpha" "picker N + 2-4 excludes item 1"
    assert_contains "$out" "beta" "picker N + 2-4 includes item 2"
    assert_contains "$out" "delta" "picker N + 2-4 includes item 4"
  else
    fail "picker N + 2-4 + y"
  fi

  # Test Q (quit) returns non-zero without selecting
  if printf 'Q\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "0" "${items[@]}" >/dev/null 2>&1; then
    fail "picker Q returns non-zero"
  else
    pass "picker Q returns non-zero"
  fi

  # Test confirmation defaults to N (empty Enter after selection aborts)
  if printf 'A\n\n\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "0" "${items[@]}" >/dev/null 2>&1; then
    fail "picker confirmation defaults to N"
  else
    pass "picker confirmation defaults to N"
  fi
}

test_picker_continue_prompt_and_keys() {
  # shellcheck source=/dev/null
  source "$REPO_ROOT/lib/picker.sh"

  local items=(
    "alpha|100|0|acc1|0"
    "beta|200|0|acc1|0"
  )

  # Test G continues
  local out_g=""
  if out_g="$(printf 'A\nG\ny\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "0" "${items[@]}" 2>/dev/null)"; then
    assert_contains "$out_g" "alpha" "picker G continues and returns selection"
  else
    fail "picker G continues and returns selection"
  fi

  # Test g continues
  local out_g_lower=""
  if out_g_lower="$(printf 'A\ng\ny\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "0" "${items[@]}" 2>/dev/null)"; then
    assert_contains "$out_g_lower" "beta" "picker g continues and returns selection"
  else
    fail "picker g continues and returns selection"
  fi

  # Test empty Enter continues and prompt text + repeated A message
  local stderr_out=""
  local stdout_out=""
  local err_file="$TMP_DIR/picker_err.txt"
  stdout_out="$(printf 'A\nA\n\ny\n' | GDF_PICKER_PAGE_SIZE=10 gdf_pick_items "Test" "0" "${items[@]}" 2>"$err_file")" || true
  stderr_out="$(cat "$err_file")"

  assert_contains "$stdout_out" "alpha" "picker empty Enter continues and returns selection"
  assert_contains "$stderr_out" "Commands: A=select all  N=none  number/range=toggle  F=filter  P=page  E num=expand  G or Enter=continue  Q=back" "picker displays updated prompt line"
  assert_contains "$stderr_out" "All items already selected. Press Enter or G to continue." "picker prints message on repeated A when all selected"
}

test_option2_and_protected_files() {
  local runner="$REPO_ROOT/gdrive-fixer"
  if [ ! -x "$runner" ]; then
    fail "gdrive-fixer executable exists"
    return
  fi

  local base="$TMP_DIR/opt2"
  mkdir -p "$base"
  setup_fake_env "$base"

  # Run Option 2 with A (select all) and confirmation 'y'
  GDF_DRIVEFS_ROOT="$base/drivefs" \
    GDF_GROUP_CONTAINER_ROOT="$base/group" \
    GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_TRASH_CMD="$base/calls/trash_stub.sh" \
    GDF_QUIT_DRIVE_CMD="$base/calls/quit_stub.sh" \
    GDF_PGREP_DRIVE_CMD="$base/calls/pgrep_stub.sh" \
    GDF_OPEN_DRIVE_CMD="$base/calls/open_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    GDF_NONINTERACTIVE_WAIT=0 \
    "$runner" <<<$'2\nA\n\ny\n\nQ\n' >/dev/null 2>&1 || true

  local calls
  calls="$(cat "$base/calls/log.txt")"
  assert_contains "$calls" "TRASH:$base/drivefs/Crashpad/report.dmp" "Option 2 trashes Crashpad contents"
  assert_contains "$calls" "TRASH:$base/drivefs/canceled_uploads/acc1" "Option 2 trashes canceled_uploads contents"
  assert_contains "$calls" "TRASH:$base/drivefs/111111111111111111111/content_cache/chunk1" "Option 2 trashes content_cache contents"
  assert_not_contains "$calls" "root_preference_sqlite.db" "Option 2 never touches .db"
  assert_not_contains "$calls" "pid.txt" "Option 2 never touches pid.txt"
  assert_not_contains "$calls" "SingleInstance.lock" "Option 2 never touches SingleInstance.lock"
  assert_not_contains "$calls" "Resources" "Option 2 never touches Resources"
  assert_not_contains "$calls" "metadata_sqlite_db" "Option 2 never touches account metadata DB"
  assert_not_contains "$calls" "drive_fs.txt" "Option 2 preserves current drive_fs.txt log"
  assert_file_exists "$base/drivefs/root_preference_sqlite.db" "Protected DB still exists"
  assert_file_exists "$base/cloud/GoogleDrive-user1@example.com/My Drive/Projects/movie.mov" "CloudStorage untouched by Option 2"
}

test_option1_evict_only() {
  local runner="$REPO_ROOT/gdrive-fixer"
  if [ ! -x "$runner" ]; then
    fail "gdrive-fixer executable exists for Option 1"
    return
  fi

  local base="$TMP_DIR/opt1"
  mkdir -p "$base"
  setup_fake_env "$base"

  # Run Option 1: select A (all), Enter, y
  GDF_DRIVEFS_ROOT="$base/drivefs" \
    GDF_GROUP_CONTAINER_ROOT="$base/group" \
    GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_TRASH_CMD="$base/calls/trash_stub.sh" \
    GDF_EVICT_CMD="$base/calls/evict_stub.sh" \
    GDF_OFFLINE_OFF_CMD="$base/calls/offline_off_stub.sh" \
    GDF_EVAL_CMD="$base/calls/eval_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    GDF_NONINTERACTIVE_WAIT=0 \
    "$runner" <<<$'1\nA\n\ny\n\nQ\n' >/dev/null 2>&1 || true

  local calls
  calls="$(cat "$base/calls/log.txt")"
  assert_not_contains "$calls" "TRASH:" "Option 1 never calls trash"
  assert_contains "$calls" "OFFLINE_OFF:" "Option 1 turns Available offline off for pinned item"
  assert_contains "$calls" "EVICT:" "Option 1 calls evict stub"
  assert_file_exists "$base/cloud/GoogleDrive-user1@example.com/My Drive/Projects/movie.mov" "CloudStorage file never deleted"
  assert_file_exists "$base/cloud/GoogleDrive-user2@example.com (08-12-26 8:09 PM)/My Drive/notes.pdf" "CloudStorage file with spaces never deleted"
}

test_dry_run_changes_nothing() {
  local runner="$REPO_ROOT/gdrive-fixer"
  if [ ! -x "$runner" ]; then
    fail "gdrive-fixer executable exists for dry-run"
    return
  fi

  local base="$TMP_DIR/dry"
  mkdir -p "$base"
  setup_fake_env "$base"

  GDF_DRIVEFS_ROOT="$base/drivefs" \
    GDF_GROUP_CONTAINER_ROOT="$base/group" \
    GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_TRASH_CMD="$base/calls/trash_stub.sh" \
    GDF_EVICT_CMD="$base/calls/evict_stub.sh" \
    GDF_OFFLINE_OFF_CMD="$base/calls/offline_off_stub.sh" \
    GDF_EVAL_CMD="$base/calls/eval_stub.sh" \
    GDF_QUIT_DRIVE_CMD="$base/calls/quit_stub.sh" \
    GDF_PGREP_DRIVE_CMD="$base/calls/pgrep_stub.sh" \
    GDF_OPEN_DRIVE_CMD="$base/calls/open_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    GDF_NONINTERACTIVE_WAIT=0 \
    "$runner" --dry-run <<<$'1\nA\n\ny\n\n2\n\ny\n\nQ\n' >/dev/null 2>&1 || true

  local calls
  calls="$(cat "$base/calls/log.txt")"
  assert_not_contains "$calls" "TRASH:" "Dry-run never trashes"
  assert_not_contains "$calls" "EVICT:" "Dry-run never evicts"
  assert_not_contains "$calls" "OFFLINE_OFF:" "Dry-run never changes offline flag"
  assert_not_contains "$calls" "QUIT_DRIVE" "Dry-run never quits Google Drive"
}

test_option1_allowlist_denylist() {
  # shellcheck source=/dev/null
  source "$REPO_ROOT/lib/option1.sh"

  if ! declare -F _gdf_validate_menu_title >/dev/null 2>&1; then
    fail "_gdf_validate_menu_title exists"
    return
  fi

  if _gdf_validate_menu_title "Remove Download"; then
    pass "allowlist accepts exact Remove Download"
  else
    fail "allowlist accepts exact Remove Download"
  fi

  if _gdf_validate_menu_title "Online only"; then
    pass "allowlist accepts exact Online only"
  else
    fail "allowlist accepts exact Online only"
  fi

  local bad
  for bad in "Move to Trash" "Delete" "Rename" "Duplicate" "Compress \"foo\"" "Remove Download and Trash" "Open"; do
    if _gdf_validate_menu_title "$bad"; then
      fail "denylist/allowlist rejects: $bad"
    else
      pass "denylist/allowlist rejects: $bad"
    fi
  done
}

test_option1_stops_on_first_failure() {
  local runner="$REPO_ROOT/gdrive-fixer"
  local base="$TMP_DIR/opt1_stop"
  mkdir -p "$base"
  setup_fake_env "$base"

  # Add a second top-level file so 2 items are selected
  printf 'second' >"$base/cloud/GoogleDrive-user1@example.com/My Drive/second.txt"

  cat >"$base/calls/verify_fail_stub.sh" <<'EOF'
#!/bin/bash
printf 'VERIFY:%s\n' "$1" >>"$GDF_TEST_CALLS_LOG"
# Fail verification on the first item
exit 1
EOF
  chmod +x "$base/calls/verify_fail_stub.sh"

  local out=""
  out="$(GDF_DRIVEFS_ROOT="$base/drivefs" \
    GDF_GROUP_CONTAINER_ROOT="$base/group" \
    GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_EVICT_CMD="$base/calls/evict_stub.sh" \
    GDF_OFFLINE_OFF_CMD="$base/calls/offline_off_stub.sh" \
    GDF_EVAL_CMD="$base/calls/eval_stub.sh" \
    GDF_VERIFY_EVICT_CMD="$base/calls/verify_fail_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    GDF_NONINTERACTIVE_WAIT=0 \
    "$runner" <<<$'1\nA\n\ny\n\nQ\n' 2>&1 || true)"

  local evict_count
  evict_count="$(grep -c '^EVICT:' "$base/calls/log.txt" || true)"
  if [ "$evict_count" -eq 1 ]; then
    pass "Option 1 stops after first verification failure"
  else
    fail "Option 1 stops after first verification failure (evicted $evict_count items)"
  fi
  assert_contains "$out" "Stopped" "Option 1 prints stop message on verification failure"
}

test_option1_accessibility_check() {
  local runner="$REPO_ROOT/gdrive-fixer"
  local base="$TMP_DIR/opt1_a11y"
  mkdir -p "$base"
  setup_fake_env "$base"

  cat >"$base/calls/a11y_fail_stub.sh" <<'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "$base/calls/a11y_fail_stub.sh"

  local out=""
  out="$(GDF_DRIVEFS_ROOT="$base/drivefs" \
    GDF_GROUP_CONTAINER_ROOT="$base/group" \
    GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_ACCESSIBILITY_CHECK_CMD="$base/calls/a11y_fail_stub.sh" \
    GDF_EVICT_CMD="$base/calls/evict_stub.sh" \
    GDF_OFFLINE_OFF_CMD="$base/calls/offline_off_stub.sh" \
    GDF_EVAL_CMD="$base/calls/eval_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    GDF_NONINTERACTIVE_WAIT=0 \
    "$runner" <<<$'1\nA\n\ny\n\nQ\n' 2>&1 || true)"

  assert_contains "$out" "System Settings > Privacy & Security > Accessibility > Terminal" "Option 1 prints Accessibility instructions when missing"
  local calls
  calls="$(cat "$base/calls/log.txt")"
  assert_not_contains "$calls" "EVICT:" "Option 1 does not evict when Accessibility is missing"
}

test_option1_test_one_flag() {
  local runner="$REPO_ROOT/gdrive-fixer"
  local base="$TMP_DIR/opt1_one"
  mkdir -p "$base"
  setup_fake_env "$base"

  local target="$base/cloud/GoogleDrive-user1@example.com/My Drive/Projects/movie.mov"

  # Default N aborts
  GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_EVICT_CMD="$base/calls/evict_stub.sh" \
    GDF_OFFLINE_OFF_CMD="$base/calls/offline_off_stub.sh" \
    GDF_EVAL_CMD="$base/calls/eval_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    "$runner" --test-one "$target" <<<$'\n' >/dev/null 2>&1 || true

  assert_not_contains "$(cat "$base/calls/log.txt")" "EVICT:" "--test-one confirmation defaults to N"

  # Confirm y evicts only that one file
  GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_EVICT_CMD="$base/calls/evict_stub.sh" \
    GDF_OFFLINE_OFF_CMD="$base/calls/offline_off_stub.sh" \
    GDF_EVAL_CMD="$base/calls/eval_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    "$runner" --test-one "$target" <<<$'y\n' >/dev/null 2>&1 || true

  assert_contains "$(cat "$base/calls/log.txt")" "EVICT:$target" "--test-one evicts the single specified file"
}

test_option2_risky_categories_unticked_by_default() {
  local runner="$REPO_ROOT/gdrive-fixer"
  local base="$TMP_DIR/opt2_def"
  mkdir -p "$base"
  setup_fake_env "$base"

  local out=""
  out="$(GDF_DRIVEFS_ROOT="$base/drivefs" \
    GDF_GROUP_CONTAINER_ROOT="$base/group" \
    GDF_CLOUDSTORAGE_ROOT="$base/cloud" \
    GDF_LOG_DIR="$base/logs" \
    GDF_TRASH_CMD="$base/calls/trash_stub.sh" \
    GDF_QUIT_DRIVE_CMD="$base/calls/quit_stub.sh" \
    GDF_PGREP_DRIVE_CMD="$base/calls/pgrep_stub.sh" \
    GDF_OPEN_DRIVE_CMD="$base/calls/open_stub.sh" \
    GDF_TEST_CALLS_LOG="$base/calls/log.txt" \
    GDF_NONINTERACTIVE_WAIT=0 \
    "$runner" <<<$'2\n\ny\n\nQ\n' 2>&1 || true)"

  assert_contains "$out" "may contain the only copy of a file you moved into Drive and then cancelled. Check the Trash before emptying." "Option 2 shows warning for canceled_uploads/lost_and_found"
  local calls
  calls="$(cat "$base/calls/log.txt")"
  assert_contains "$calls" "TRASH:$base/drivefs/Crashpad/report.dmp" "Option 2 default still trashes Crashpad"
  assert_not_contains "$calls" "canceled_uploads" "Option 2 unticks canceled_uploads by default"
  assert_not_contains "$calls" "lost_and_found" "Option 2 unticks lost_and_found by default"
}

test_picker_commands
test_picker_continue_prompt_and_keys
test_option2_and_protected_files
test_option1_evict_only
test_dry_run_changes_nothing
test_option1_allowlist_denylist
test_option1_stops_on_first_failure
test_option1_accessibility_check
test_option1_test_one_flag
test_option2_risky_categories_unticked_by_default

printf '\nTests: %d total, %d passed, %d failed\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[ "$TESTS_FAILED" -eq 0 ]
