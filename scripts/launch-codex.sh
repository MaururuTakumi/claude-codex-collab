#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: launch-codex.sh <project_dir> [--message-file FILE | --prompt-file FILE]
                       [--last-message-file FILE] [--timeout SECONDS]

Runs Codex non-interactively in the project directory. The final assistant
message is written via Codex's -o/--output-last-message support.
EOF
}

if [ $# -lt 1 ]; then
  usage >&2
  exit 2
fi

PROJECT_DIR="$(collab_abs_dir "$1")"
shift

MESSAGE_FILE=""
PROMPT_FILE=""
LAST_MESSAGE_FILE=""
TIMEOUT_OVERRIDE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --message-file) MESSAGE_FILE="${2:?missing --message-file value}"; shift 2 ;;
    --prompt-file) PROMPT_FILE="${2:?missing --prompt-file value}"; shift 2 ;;
    --last-message-file) LAST_MESSAGE_FILE="${2:?missing --last-message-file value}"; shift 2 ;;
    --timeout) TIMEOUT_OVERRIDE="${2:?missing --timeout value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

collab_load_config "$PROJECT_DIR"

STATE_DIR="$(collab_state_dir "$PROJECT_DIR")"
RUN_DIR="$STATE_DIR/run"
SPOOL_DIR="$STATE_DIR/spool"
mkdir -p "$RUN_DIR" "$SPOOL_DIR"

if [ -z "$PROMPT_FILE" ]; then
  if [ -z "$MESSAGE_FILE" ]; then
    echo "Either --message-file or --prompt-file is required" >&2
    exit 2
  fi
  if [ ! -f "$MESSAGE_FILE" ]; then
    echo "Message file not found: $MESSAGE_FILE" >&2
    exit 1
  fi
  PROMPT_FILE="$SPOOL_DIR/prompt-$(date -u +%Y%m%dT%H%M%SZ)-$$.md"
  TEAM_ESC="$(collab_sed_replacement "${COLLAB_TEAM:-}")"
  PROJECT_DIR_ESC="$(collab_sed_replacement "$PROJECT_DIR")"
  AGMSG_DIR_ESC="$(collab_sed_replacement "${COLLAB_AGMSG_DIR:-$HOME/.agents/skills/agmsg}")"
  {
    if [ -f "$SKILL_DIR/templates/codex-loop-prompt.md" ]; then
      sed \
        -e "s/{{TEAM_NAME}}/$TEAM_ESC/g" \
        -e "s/{{PROJECT_PATH}}/$PROJECT_DIR_ESC/g" \
        -e "s/{{AGMSG_DIR}}/$AGMSG_DIR_ESC/g" \
        "$SKILL_DIR/templates/codex-loop-prompt.md" | sed -n '1,260p'
    fi
    printf '\n## Incoming claude message\n\n'
    sed -n '1,400p' "$MESSAGE_FILE"
  } > "$PROMPT_FILE"
  chmod 600 "$PROMPT_FILE" 2>/dev/null || true
fi

if [ ! -f "$PROMPT_FILE" ]; then
  echo "Prompt file not found: $PROMPT_FILE" >&2
  exit 1
fi

if [ -z "$LAST_MESSAGE_FILE" ]; then
  LAST_MESSAGE_FILE="$RUN_DIR/last-message-$$.txt"
fi
: > "$LAST_MESSAGE_FILE"
chmod 600 "$LAST_MESSAGE_FILE" 2>/dev/null || true

CODEX_BIN="${COLLAB_CODEX_BIN:-codex}"
CODEX_FLAGS="${COLLAB_CODEX_FLAGS:-exec --skip-git-repo-check --dangerously-bypass-approvals-and-sandbox --dangerously-bypass-hook-trust --json}"
TIMEOUT_SECONDS="${TIMEOUT_OVERRIDE:-${COLLAB_BRIDGE_TIMEOUT_SECONDS:-600}}"

IFS=' ' read -r -a CODEX_FLAG_ARRAY <<< "$CODEX_FLAGS"
export COLLAB_PROJECT_DIR COLLAB_TEAM COLLAB_AGMSG_DIR COLLAB_SKILL_DIR
export COLLAB_CLAUDE_AGENT COLLAB_CODEX_AGENT

(
  cd "$PROJECT_DIR"
  collab_run_with_timeout "$TIMEOUT_SECONDS" \
    "$CODEX_BIN" "${CODEX_FLAG_ARRAY[@]}" -C "$PROJECT_DIR" -o "$LAST_MESSAGE_FILE" - \
    < "$PROMPT_FILE"
)
