#!/usr/bin/env bash
set -euo pipefail

BRIDGE_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$BRIDGE_DIR/.." && pwd)"
SCRIPT_DIR="$SKILL_DIR/scripts"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: agmsg-codex-bridge.sh <start|run|run-once|status|stop> <project_dir>

Project-local bridge for claude-codex-collab. It polls codex's agmsg inbox,
spools raw inbox output, invokes Codex with that payload, and stores Codex's
last message for audit. Successful replies to claude are Codex's responsibility.
EOF
}

project_arg() {
  if [ $# -lt 1 ]; then
    usage >&2
    exit 2
  fi
  collab_abs_dir "$1"
}

bridge_dirs() {
  STATE_DIR="$(collab_state_dir "$PROJECT_DIR")"
  RUN_DIR="$STATE_DIR/run"
  LOG_DIR="$STATE_DIR/logs"
  SPOOL_DIR="$STATE_DIR/spool"
  PID_FILE="$RUN_DIR/bridge.pid"
  CODEX_PID_FILE="$RUN_DIR/codex.pid"
  LOCK_DIR="$RUN_DIR/bridge.lock"
  DISABLED_FILE="$STATE_DIR/.collab-disabled"
  ROOT_DISABLED_FILE="$PROJECT_DIR/.bridge-disabled"
  mkdir -p "$RUN_DIR" "$LOG_DIR" "$SPOOL_DIR"
  chmod 700 "$STATE_DIR" "$RUN_DIR" "$LOG_DIR" "$SPOOL_DIR" 2>/dev/null || true
}

bridge_log() {
  local message="${1:-}"
  printf '%s %s\n' "$(collab_now_utc)" "$message" >> "$LOG_DIR/bridge.log"
}

lock_is_stale() {
  local ttl="${COLLAB_BRIDGE_LOCK_TTL_SECONDS:-300}"
  local lock_pid=""
  local now mtime age
  [ -f "$LOCK_DIR/pid" ] && lock_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
  if [ -n "$lock_pid" ] && collab_pid_alive "$lock_pid" && collab_is_bridge_pid "$lock_pid" "$PROJECT_DIR"; then
    return 1
  fi
  case "$ttl" in ''|*[!0-9]*) ttl=300 ;; esac
  mtime="$(collab_stat_mtime "$LOCK_DIR" 2>/dev/null || echo 0)"
  now="$(date +%s)"
  age=$(( now - mtime ))
  [ "$age" -ge "$ttl" ]
}

acquire_lock() {
  if mkdir "$LOCK_DIR" 2>/dev/null; then
    printf '%s\n' "$$" > "$LOCK_DIR/pid"
    printf '%s\n' "$$" > "$PID_FILE"
    return 0
  fi
  if lock_is_stale; then
    rm -rf "$LOCK_DIR"
    if mkdir "$LOCK_DIR" 2>/dev/null; then
      printf '%s\n' "$$" > "$LOCK_DIR/pid"
      printf '%s\n' "$$" > "$PID_FILE"
      bridge_log "recovered stale lock"
      return 0
    fi
  fi
  return 1
}

release_lock() {
  local lock_pid=""
  [ -f "$LOCK_DIR/pid" ] && lock_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
  if [ "$lock_pid" = "$$" ]; then
    rm -rf "$LOCK_DIR"
  fi
  if [ -f "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$PID_FILE"
  fi
}

bridge_status_word() {
  if [ -f "$PID_FILE" ]; then
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if collab_pid_alive "$pid" && collab_is_bridge_pid "$pid" "$PROJECT_DIR"; then
      echo "running"
      return
    fi
  fi
  if [ -d "$LOCK_DIR" ]; then
    echo "stale"
    return
  fi
  echo "stopped"
}

bridge_disabled() {
  [ -f "$DISABLED_FILE" ] || [ -f "$ROOT_DISABLED_FILE" ]
}

send_failure() {
  local job_id="${1:?missing job id}"
  local reason="${2:?missing reason}"
  local exit_code="${3:-unknown}"
  local inbox_rel="${4:-.claude-codex-collab/spool}"
  local prompt_rel="${5:-.claude-codex-collab/spool}"
  local stderr_rel="${6:-.claude-codex-collab/run}"
  local report
  report="codex bridge failed: job=$job_id reason=$reason exit=$exit_code. Inspect inbox=$inbox_rel prompt=$prompt_rel stderr=$stderr_rel. Action: fix the local cause, then rerun scripts/collab.sh run-once for this project. Logs are redacted."
  "$COLLAB_AGMSG_DIR/scripts/send.sh" "$COLLAB_TEAM" "$COLLAB_CODEX_AGENT" "$COLLAB_CLAUDE_AGENT" "$report" >/dev/null || true
}

write_prompt() {
  local inbox_file="${1:?missing inbox file}"
  local prompt_file="${2:?missing prompt file}"
  local team_esc project_esc agmsg_esc
  team_esc="$(collab_sed_replacement "${COLLAB_TEAM:-}")"
  project_esc="$(collab_sed_replacement "$PROJECT_DIR")"
  agmsg_esc="$(collab_sed_replacement "${COLLAB_AGMSG_DIR:-$HOME/.agents/skills/agmsg}")"
  {
    if [ -f "$SKILL_DIR/templates/codex-loop-prompt.md" ]; then
      sed \
        -e "s/{{TEAM_NAME}}/$team_esc/g" \
        -e "s/{{PROJECT_PATH}}/$project_esc/g" \
        -e "s/{{AGMSG_DIR}}/$agmsg_esc/g" \
        "$SKILL_DIR/templates/codex-loop-prompt.md" | sed -n '1,260p'
    fi
    cat <<'EOF'

## agmsg inbox payload

The bridge already consumed the unread codex inbox with agmsg inbox.sh and
stored that raw output in the project-local spool. Do not run inbox.sh again
for this job. Follow the newest claude instruction in this payload, do the
implementation/test work in this project, and send your final concise result
back through agmsg send.sh exactly once.

EOF
    sed -n '1,500p' "$inbox_file"
  } > "$prompt_file"
  chmod 600 "$prompt_file" 2>/dev/null || true
}

process_once() {
  if bridge_disabled; then
    bridge_log "skip disabled"
    return 0
  fi

  local inbox_script="$COLLAB_AGMSG_DIR/scripts/inbox.sh"
  local job_id inbox_file prompt_file last_file stderr_file output status codex_pid
  job_id="$(date -u +%Y%m%dT%H%M%SZ)-$$"
  inbox_file="$SPOOL_DIR/inbox-$job_id.txt"
  prompt_file="$SPOOL_DIR/prompt-$job_id.md"
  last_file="$RUN_DIR/last-message-$job_id.txt"
  stderr_file="$RUN_DIR/codex-stderr-$job_id.log"

  set +e
  output="$("$inbox_script" "$COLLAB_TEAM" "$COLLAB_CODEX_AGENT" --quiet 2>&1)"
  status=$?
  set -e
  if [ "$status" -ne 0 ]; then
    bridge_log "inbox failed job=$job_id exit=$status"
    send_failure "$job_id" "inbox_exit" "$status" ".claude-codex-collab/spool/$(basename "$inbox_file")" ".claude-codex-collab/spool/$(basename "$prompt_file")" ".claude-codex-collab/run/$(basename "$stderr_file")"
    return "$status"
  fi
  if [ -z "$output" ]; then
    return 0
  fi

  printf '%s\n' "$output" > "$inbox_file"
  chmod 600 "$inbox_file" 2>/dev/null || true
  write_prompt "$inbox_file" "$prompt_file"
  bridge_log "processing inbox job=$job_id"
  : > "$stderr_file"
  chmod 600 "$stderr_file" 2>/dev/null || true

  set +e
  "$SCRIPT_DIR/launch-codex.sh" "$PROJECT_DIR" \
    --prompt-file "$prompt_file" \
    --last-message-file "$last_file" \
    --timeout "${COLLAB_BRIDGE_TIMEOUT_SECONDS:-600}" >/dev/null 2> "$stderr_file" &
  codex_pid=$!
  printf '%s\n' "$codex_pid" > "$CODEX_PID_FILE"
  wait "$codex_pid"
  status=$?
  set -e
  if [ -f "$CODEX_PID_FILE" ] && [ "$(cat "$CODEX_PID_FILE" 2>/dev/null || true)" = "$codex_pid" ]; then
    rm -f "$CODEX_PID_FILE"
  fi

  if [ "$status" -ne 0 ]; then
    if bridge_disabled; then
      bridge_log "codex stopped job=$job_id exit=$status"
      return 0
    fi
    bridge_log "codex failed job=$job_id exit=$status"
    send_failure "$job_id" "codex_exit" "$status" ".claude-codex-collab/spool/$(basename "$inbox_file")" ".claude-codex-collab/spool/$(basename "$prompt_file")" ".claude-codex-collab/run/$(basename "$stderr_file")"
    return "$status"
  fi
  if [ ! -s "$last_file" ]; then
    bridge_log "codex completed job=$job_id empty_last_message=true"
    return 0
  fi

  bridge_log "codex completed job=$job_id last_message=.claude-codex-collab/run/$(basename "$last_file")"
}

do_start() {
  rm -f "$DISABLED_FILE" "$ROOT_DISABLED_FILE"
  local status
  status="$(bridge_status_word)"
  if [ "$status" = "running" ]; then
    echo "bridge already running"
    return 0
  fi
  nohup "$0" run "$PROJECT_DIR" >/dev/null 2>&1 &
  echo "bridge started pid=$!"
}

do_run() {
  if ! acquire_lock; then
    bridge_log "another bridge instance is active"
    exit 0
  fi
  trap 'release_lock' EXIT INT TERM
  bridge_log "bridge run started"
  while ! bridge_disabled; do
    process_once || true
    sleep "${COLLAB_BRIDGE_INTERVAL_SECONDS:-10}"
  done
  bridge_log "bridge run stopped"
}

do_run_once() {
  if ! acquire_lock; then
    bridge_log "run-once skipped active lock"
    return 0
  fi
  trap 'release_lock' EXIT INT TERM
  process_once
}

do_status() {
  local status disabled pid
  status="$(bridge_status_word)"
  disabled=false
  bridge_disabled && disabled=true
  pid=""
  [ -f "$PID_FILE" ] && pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  local codex_pid=""
  [ -f "$CODEX_PID_FILE" ] && codex_pid="$(cat "$CODEX_PID_FILE" 2>/dev/null || true)"
  cat <<EOF
project: $PROJECT_DIR
team: $COLLAB_TEAM
state: $STATE_DIR
agmsg: $COLLAB_AGMSG_DIR
bridge: $status
pid: ${pid:-none}
codex_pid: ${codex_pid:-none}
disabled: $disabled
EOF
}

do_stop() {
  touch "$DISABLED_FILE"
  local pid="" codex_pid=""
  [ -f "$CODEX_PID_FILE" ] && codex_pid="$(cat "$CODEX_PID_FILE" 2>/dev/null || true)"
  if [ -n "$codex_pid" ] && collab_pid_alive "$codex_pid"; then
    if collab_kill_verified_tree "$codex_pid" "$PROJECT_DIR" collab_is_codex_launch_pid; then
      bridge_log "stopped in-flight codex pid=$codex_pid"
    else
      bridge_log "skip codex cleanup unverified pid=$codex_pid"
    fi
  fi
  rm -f "$CODEX_PID_FILE"

  [ -f "$PID_FILE" ] && pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [ -n "$pid" ] && collab_pid_alive "$pid" && collab_is_bridge_pid "$pid" "$PROJECT_DIR"; then
    collab_kill_verified_tree "$pid" "$PROJECT_DIR" collab_is_bridge_pid || true
  fi
  rm -f "$PID_FILE"
  [ -d "$LOCK_DIR" ] && lock_is_stale && rm -rf "$LOCK_DIR"
  echo "bridge stopped"
}

ACTION="${1:-}"
if [ $# -gt 0 ]; then
  shift
fi
case "$ACTION" in
  start|run|run-once|status|stop) ;;
  -h|--help|help|'') usage; exit 0 ;;
  *) echo "Unknown action: $ACTION" >&2; usage >&2; exit 2 ;;
esac

PROJECT_DIR="$(project_arg "$@")"
bridge_dirs
collab_load_config "$PROJECT_DIR"
collab_verify_agmsg_dir "$COLLAB_AGMSG_DIR"

case "$ACTION" in
  start) do_start ;;
  run) do_run ;;
  run-once) do_run_once ;;
  status) do_status ;;
  stop) do_stop ;;
esac
