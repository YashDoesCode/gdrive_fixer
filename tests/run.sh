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

test_option2_and_protected_files() {
  local runner="$REPO_ROOT/gdrive-fixer"
  if [ ! -x "$runner" ]; then
    fail "gdrive-fixer executable exists"
    return
  fi

  local base="$TMP_DIR/opt2"
  mkdir -p "$base"
  setup_fake_env "$base"

  # Run Option 2 with confirmation 'y'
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
    "$runner" <<<$'2\n\ny\n\nQ\n' >/dev/null 2>&1 || true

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

test_picker_commands
test_option2_and_protected_files
test_option1_evict_only
test_dry_run_changes_nothing

printf '\nTests: %d total, %d passed, %d failed\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[ "$TESTS_FAILED" -eq 0 ]
