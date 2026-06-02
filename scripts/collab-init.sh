#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: collab-init.sh [project_dir] [--team TEAM] [--force] [--no-start]

Initializes claude-codex-collab in a project:
  - ensures agmsg exists
  - joins claude and codex to the team
  - writes project-local .claude-codex-collab/config.env
  - installs CLAUDE.md from the template when absent
  - starts the project-local bridge unless --no-start is set
EOF
}

PROJECT_DIR="$PWD"
TEAM=""
FORCE=false
START_BRIDGE=true

while [ $# -gt 0 ]; do
  case "$1" in
    --team) TEAM="${2:?missing --team value}"; shift 2 ;;
    --team=*) TEAM="${1#--team=}"; shift ;;
    --force) FORCE=true; shift ;;
    --no-start) START_BRIDGE=false; shift ;;
    -h|--help) usage; exit 0 ;;
    --*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) PROJECT_DIR="$1"; shift ;;
  esac
done

PROJECT_DIR="$(collab_abs_dir "$PROJECT_DIR")"
if [ -z "$TEAM" ]; then
  TEAM="$(basename "$PROJECT_DIR")"
fi
if [ -z "$TEAM" ]; then
  TEAM="claude-codex-collab"
fi

AGMSG_DIR="$("$SCRIPT_DIR/install-agmsg.sh")"
collab_verify_agmsg_dir "$AGMSG_DIR"

STATE_DIR="$(collab_state_dir "$PROJECT_DIR")"
RUN_DIR="$STATE_DIR/run"
LOG_DIR="$STATE_DIR/logs"
SPOOL_DIR="$STATE_DIR/spool"
mkdir -p "$RUN_DIR" "$LOG_DIR" "$SPOOL_DIR"
chmod 700 "$STATE_DIR" "$RUN_DIR" "$LOG_DIR" "$SPOOL_DIR" 2>/dev/null || true

CONFIG_FILE="$(collab_config_file "$PROJECT_DIR")"
{
  collab_write_env_line COLLAB_PROJECT_DIR "$PROJECT_DIR"
  collab_write_env_line COLLAB_TEAM "$TEAM"
  collab_write_env_line COLLAB_AGMSG_DIR "$AGMSG_DIR"
  collab_write_env_line COLLAB_SKILL_DIR "$SKILL_DIR"
  collab_write_env_line COLLAB_CLAUDE_AGENT "claude"
  collab_write_env_line COLLAB_CODEX_AGENT "codex"
  collab_write_env_line COLLAB_CODEX_BIN "${COLLAB_CODEX_BIN:-codex}"
  collab_write_env_line COLLAB_CODEX_FLAGS "${COLLAB_CODEX_FLAGS:-exec --skip-git-repo-check --dangerously-bypass-approvals-and-sandbox --dangerously-bypass-hook-trust --json}"
  collab_write_env_line COLLAB_BRIDGE_INTERVAL_SECONDS "${COLLAB_BRIDGE_INTERVAL_SECONDS:-10}"
  collab_write_env_line COLLAB_BRIDGE_TIMEOUT_SECONDS "${COLLAB_BRIDGE_TIMEOUT_SECONDS:-600}"
  collab_write_env_line COLLAB_BRIDGE_LOCK_TTL_SECONDS "${COLLAB_BRIDGE_LOCK_TTL_SECONDS:-300}"
} > "$CONFIG_FILE"
chmod 600 "$CONFIG_FILE" 2>/dev/null || true

"$AGMSG_DIR/scripts/join.sh" "$TEAM" claude claude-code "$PROJECT_DIR" >/dev/null
"$AGMSG_DIR/scripts/join.sh" "$TEAM" codex codex "$PROJECT_DIR" >/dev/null

TEMPLATE="$SKILL_DIR/templates/CLAUDE.md.tmpl"
TARGET="$PROJECT_DIR/CLAUDE.md"
if [ ! -f "$TEMPLATE" ]; then
  echo "Missing template: $TEMPLATE" >&2
  exit 1
fi
if [ "$FORCE" = true ] || [ ! -f "$TARGET" ]; then
  PROJECT_NAME="$(basename "$PROJECT_DIR")"
  TEAM_ESC="$(collab_sed_replacement "$TEAM")"
  PROJECT_DIR_ESC="$(collab_sed_replacement "$PROJECT_DIR")"
  PROJECT_NAME_ESC="$(collab_sed_replacement "$PROJECT_NAME")"
  sed \
    -e "s/{{TEAM_NAME}}/$TEAM_ESC/g" \
    -e "s/{{PROJECT_PATH}}/$PROJECT_DIR_ESC/g" \
    -e "s/{{PROJECT_NAME}}/$PROJECT_NAME_ESC/g" \
    "$TEMPLATE" > "$TARGET"
fi

rm -f "$STATE_DIR/.collab-disabled"

if [ "$START_BRIDGE" = true ]; then
  "$SKILL_DIR/bridge/agmsg-codex-bridge.sh" start "$PROJECT_DIR"
fi

cat <<EOF
claude-codex-collab initialized
project: $PROJECT_DIR
team: $TEAM
state: $STATE_DIR
agmsg: $AGMSG_DIR
bridge: $([ "$START_BRIDGE" = true ] && echo started || echo not-started)
EOF
