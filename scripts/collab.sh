#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

usage() {
  cat <<'EOF'
Usage: collab.sh <command> [args]

Commands:
  init [project_dir] [--team TEAM] [--force] [--no-start]
  start [project_dir]
  status [project_dir]
  stop [project_dir]
  run-once [project_dir]
  update
EOF
}

COMMAND="${1:-help}"
if [ $# -gt 0 ]; then
  shift
fi

case "$COMMAND" in
  init)
    exec "$SCRIPT_DIR/collab-init.sh" "$@"
    ;;
  start)
    exec "$SKILL_DIR/bridge/agmsg-codex-bridge.sh" start "${1:-$PWD}"
    ;;
  status)
    exec "$SKILL_DIR/bridge/agmsg-codex-bridge.sh" status "${1:-$PWD}"
    ;;
  stop)
    exec "$SKILL_DIR/bridge/agmsg-codex-bridge.sh" stop "${1:-$PWD}"
    ;;
  run-once)
    exec "$SKILL_DIR/bridge/agmsg-codex-bridge.sh" run-once "${1:-$PWD}"
    ;;
  update)
    exec "$SCRIPT_DIR/install-agmsg.sh" --update
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    echo "Unknown command: $COMMAND" >&2
    usage >&2
    exit 2
    ;;
esac
