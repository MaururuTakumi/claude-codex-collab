#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: collab.sh <command> [args]

Commands:
  init [project_dir] [--team TEAM] [--force] [--no-start]
  start [project_dir]
  status [project_dir]
  stop [project_dir]
  run-once [project_dir]
  doctor [project_dir]
  update
EOF
}

DOCTOR_REQUIRED_MISSING=0

doctor_ok() {
  local item="${1:?missing item}"
  local detail="${2:?missing detail}"
  printf 'OK %s: %s\n' "$item" "$detail"
}

doctor_missing() {
  local required="${1:?missing required flag}"
  local item="${2:?missing item}"
  local detail="${3:?missing detail}"
  local hint="${4:?missing hint}"
  printf 'MISSING %s: %s Hint: %s\n' "$item" "$detail" "$hint"
  if [ "$required" = "required" ]; then
    DOCTOR_REQUIRED_MISSING=1
  fi
}

doctor_command() {
  local command_name="${1:?missing command}"
  local hint="${2:?missing hint}"
  if command -v "$command_name" >/dev/null 2>&1; then
    doctor_ok "$command_name command" "available"
  else
    doctor_missing required "$command_name command" "not found" "$hint"
  fi
}

doctor_resolve_project_dir() {
  local project="${1:-$PWD}"
  if [ -d "$project" ]; then
    cd "$project" && pwd -P
    return 0
  fi
  printf '%s\n' "$project"
  return 1
}

doctor_load_config_if_present() {
  local project="${1:?missing project}"
  local config env_codex_set env_codex_value env_agmsg_set env_agmsg_value
  config="$(collab_config_file "$project")"
  if [ ! -f "$config" ]; then
    return 1
  fi

  env_codex_set=false
  env_codex_value=""
  if [ "${COLLAB_CODEX_BIN+x}" = x ]; then
    env_codex_set=true
    env_codex_value="$COLLAB_CODEX_BIN"
  fi
  env_agmsg_set=false
  env_agmsg_value=""
  if [ "${COLLAB_AGMSG_DIR+x}" = x ]; then
    env_agmsg_set=true
    env_agmsg_value="$COLLAB_AGMSG_DIR"
  fi

  # shellcheck disable=SC1090
  source "$config"

  if [ "$env_codex_set" = true ]; then
    COLLAB_CODEX_BIN="$env_codex_value"
  fi
  if [ "$env_agmsg_set" = true ]; then
    COLLAB_AGMSG_DIR="$env_agmsg_value"
  fi

  doctor_ok "project config" "found"
  return 0
}

doctor_codex() {
  local project="${1:?missing project}"
  local codex_bin="${COLLAB_CODEX_BIN:-codex}"
  if [ -z "$codex_bin" ]; then
    doctor_missing required "codex binary" "COLLAB_CODEX_BIN is empty" "set COLLAB_CODEX_BIN to a Codex executable or rerun scripts/collab.sh init"
    return
  fi

  case "$codex_bin" in
    /*)
      if [ -x "$codex_bin" ] && [ ! -d "$codex_bin" ]; then
        doctor_ok "codex binary" "available"
      else
        doctor_missing required "codex binary" "configured executable is not available" "install Codex or set COLLAB_CODEX_BIN to an executable path"
      fi
      ;;
    */*)
      if (cd "$project" && [ -x "$codex_bin" ] && [ ! -d "$codex_bin" ]); then
        doctor_ok "codex binary" "available"
      else
        doctor_missing required "codex binary" "configured executable is not available" "install Codex or set COLLAB_CODEX_BIN to an executable path"
      fi
      ;;
    *)
      if command -v "$codex_bin" >/dev/null 2>&1; then
        doctor_ok "codex binary" "available"
      else
        doctor_missing required "codex binary" "configured command is not on PATH" "install Codex or set COLLAB_CODEX_BIN to an executable path"
      fi
      ;;
  esac
}

doctor_agmsg_scripts() {
  local agmsg_dir="${COLLAB_AGMSG_DIR:-$HOME/.agents/skills/agmsg}"
  local script missing=""
  for script in $(collab_required_agmsg_scripts); do
    if [ ! -x "$agmsg_dir/scripts/$script" ]; then
      missing="${missing:+$missing }$script"
    fi
  done
  if [ -z "$missing" ]; then
    doctor_ok "agmsg scripts" "join.sh inbox.sh send.sh team.sh executable"
  else
    doctor_missing required "agmsg scripts" "missing $missing" "run scripts/collab.sh init or set COLLAB_AGMSG_DIR to an agmsg install with required scripts"
  fi
}

doctor_bridge_state() {
  local project="${1:?missing project}"
  local state_dir run_dir pid_file lock_dir disabled_file root_disabled_file status pid
  state_dir="$(collab_state_dir "$project")"
  run_dir="$state_dir/run"
  pid_file="$run_dir/bridge.pid"
  lock_dir="$run_dir/bridge.lock"
  disabled_file="$state_dir/.collab-disabled"
  root_disabled_file="$project/.bridge-disabled"
  status="stopped"
  pid=""

  if [ -f "$pid_file" ]; then
    pid="$(cat "$pid_file" 2>/dev/null || true)"
    if collab_pid_alive "$pid" && collab_is_bridge_pid "$pid" "$project"; then
      status="running"
    else
      doctor_missing optional "bridge state" "stale bridge pid file" "run scripts/collab.sh stop <project_dir>, then start it again if needed"
      return
    fi
  elif [ -d "$lock_dir" ]; then
    doctor_missing optional "bridge state" "stale bridge lock" "verify no bridge is running, then run scripts/collab.sh stop <project_dir>"
    return
  fi

  if [ -f "$disabled_file" ] || [ -f "$root_disabled_file" ]; then
    doctor_ok "bridge state" "$status, disabled"
  else
    doctor_ok "bridge state" "$status"
  fi
}

doctor() {
  local project_arg="${1:-$PWD}"
  local project_dir has_config
  if ! project_dir="$(doctor_resolve_project_dir "$project_arg")"; then
    doctor_missing required "project directory" "not found" "pass an existing project directory or run from inside the project"
    exit 1
  fi

  has_config=false
  if doctor_load_config_if_present "$project_dir"; then
    has_config=true
  fi

  doctor_command bash "install bash and make it available on PATH"
  doctor_command sqlite3 "install sqlite3; on macOS, use the system sqlite3 or brew install sqlite"
  doctor_command git "install Git and make it available on PATH"
  doctor_codex "$project_dir"
  doctor_agmsg_scripts

  if [ "$has_config" = true ]; then
    doctor_bridge_state "$project_dir"
  fi

  if [ "$DOCTOR_REQUIRED_MISSING" -ne 0 ]; then
    exit 1
  fi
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
  doctor)
    doctor "${1:-$PWD}"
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
