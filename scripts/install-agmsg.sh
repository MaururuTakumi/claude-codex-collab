#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: install-agmsg.sh [--update]

Ensures agmsg is available and prints its directory on stdout.

Environment:
  COLLAB_AGMSG_DIR   Override install/reuse directory.
  COLLAB_AGMSG_REF   Git ref to checkout when cloning/updating (default: main).
EOF
}

UPDATE=false
while [ $# -gt 0 ]; do
  case "$1" in
    --update) UPDATE=true ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

AGMSG_DIR="${COLLAB_AGMSG_DIR:-$HOME/.agents/skills/agmsg}"
AGMSG_REF="${COLLAB_AGMSG_REF:-main}"
REPO_URL="${COLLAB_AGMSG_REPO:-https://github.com/fujibee/agmsg.git}"

if [ -d "$AGMSG_DIR" ]; then
  if [ "$UPDATE" = true ] && [ -d "$AGMSG_DIR/.git" ]; then
    git -C "$AGMSG_DIR" fetch --quiet origin "$AGMSG_REF" >&2
    git -C "$AGMSG_DIR" checkout --quiet "$AGMSG_REF" >&2
    git -C "$AGMSG_DIR" pull --ff-only --quiet origin "$AGMSG_REF" >&2 || true
  fi
  collab_verify_agmsg_dir "$AGMSG_DIR"
  printf '%s\n' "$AGMSG_DIR"
  exit 0
fi

if ! command -v git >/dev/null 2>&1; then
  echo "git is required to install agmsg into $AGMSG_DIR" >&2
  exit 1
fi

mkdir -p "$(dirname "$AGMSG_DIR")"
git clone --quiet --depth 1 --branch "$AGMSG_REF" "$REPO_URL" "$AGMSG_DIR" >&2 || {
  rm -rf "$AGMSG_DIR"
  git clone --quiet "$REPO_URL" "$AGMSG_DIR" >&2
  git -C "$AGMSG_DIR" checkout --quiet "$AGMSG_REF" >&2
}

collab_verify_agmsg_dir "$AGMSG_DIR"
printf '%s\n' "$AGMSG_DIR"
