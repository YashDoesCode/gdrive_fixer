#!/bin/bash
# Double-click macOS Terminal launcher for gdrive-fixer.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
"$SCRIPT_DIR/gdrive-fixer" "$@"
exit_code=$?

if [ "${GDF_NONINTERACTIVE_WAIT:-1}" != "0" ]; then
  printf '\nPress Enter to close this window...'
  IFS= read -r _ || true
fi

exit "$exit_code"
