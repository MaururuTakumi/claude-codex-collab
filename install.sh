#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
DEST="${HOME}/.claude/skills/claude-codex-collab"
FORCE=false

usage() {
  cat <<'EOF'
Usage: install.sh [--dest DIR] [--force]

Installs this skill into ~/.claude/skills/claude-codex-collab by default.
Existing non-empty destinations are left untouched unless --force is used.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dest) DEST="${2:?missing --dest value}"; shift 2 ;;
    --force) FORCE=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -e "$DEST" ] && [ "$(find "$DEST" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' ')" != "0" ]; then
  if [ "$FORCE" != true ]; then
    echo "Destination exists and is not empty: $DEST" >&2
    echo "Re-run with --force to replace it." >&2
    exit 1
  fi
  rm -rf "$DEST"
fi

mkdir -p "$DEST"
(
  cd "$ROOT"
  tar --exclude .git --exclude '.claude-codex-collab' -cf - .
) | (
  cd "$DEST"
  tar -xf -
)

chmod +x "$DEST"/scripts/*.sh "$DEST"/bridge/*.sh "$DEST"/test/run.sh "$DEST"/install.sh 2>/dev/null || true
echo "Installed claude-codex-collab skill to $DEST"
