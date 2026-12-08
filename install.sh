#!/bin/bash
# Symlink gdrive-fixer into ~/.local/bin and check PATH.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"
TARGET_DIR="${HOME}/.local/bin"
SOURCE_BIN="${REPO_ROOT}/gdrive-fixer"
LINK_PATH="${TARGET_DIR}/gdrive-fixer"

mkdir -p "$TARGET_DIR"
ln -sf "$SOURCE_BIN" "$LINK_PATH"
printf 'Installed symlink: %s -> %s\n' "$LINK_PATH" "$SOURCE_BIN"

case ":${PATH}:" in
  *":${TARGET_DIR}:"*)
    printf '%s is already on your PATH.\n' "$TARGET_DIR"
    ;;
  *)
    printf 'Note: %s is not on your PATH.\n' "$TARGET_DIR"
    printf 'Add this line to ~/.zshrc to run gdrive-fixer from anywhere:\n'
    printf "  export PATH=\"\$HOME/.local/bin:\$PATH\"\n"
    ;;
esac
