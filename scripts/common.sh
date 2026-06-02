#!/usr/bin/env bash
set -euo pipefail

collab_script_dir() {
  cd "$(dirname "${BASH_SOURCE[0]}")" && pwd
}

collab_skill_dir() {
  local script_dir
  script_dir="$(collab_script_dir)"
  cd "$script_dir/.." && pwd
}

collab_abs_dir() {
  local dir="${1:?missing directory}"
  mkdir -p "$dir"
  cd "$dir" && pwd -P
}

collab_state_dir() {
  local project="${1:?missing project}"
  printf '%s/.claude-codex-collab\n' "$project"
}

collab_config_file() {
  local project="${1:?missing project}"
  printf '%s/config.env\n' "$(collab_state_dir "$project")"
}

collab_quote_env() {
  printf "'%s'" "$(printf '%s' "${1:-}" | sed "s/'/'\\\\''/g")"
}

collab_write_env_line() {
  local key="${1:?missing key}"
  local value="${2:-}"
  printf '%s=%s\n' "$key" "$(collab_quote_env "$value")"
}

collab_sed_replacement() {
  printf '%s' "${1:-}" | sed 's/[\/&]/\\&/g'
}

collab_load_config() {
  local project="${1:?missing project}"
  local config
  config="$(collab_config_file "$project")"
  if [ ! -f "$config" ]; then
    echo "Missing collab config: $config" >&2
    return 1
  fi
  # shellcheck disable=SC1090
  source "$config"
}

collab_required_agmsg_scripts() {
  printf '%s\n' join.sh inbox.sh send.sh team.sh
}

collab_verify_agmsg_dir() {
  local agmsg_dir="${1:?missing agmsg dir}"
  local script
  for script in $(collab_required_agmsg_scripts); do
    if [ ! -x "$agmsg_dir/scripts/$script" ]; then
      echo "Missing required agmsg script: $agmsg_dir/scripts/$script" >&2
      return 1
    fi
  done
}

collab_now_utc() {
  date -u +%Y-%m-%dT%H:%M:%SZ
}

collab_stat_mtime() {
  local path="${1:?missing path}"
  if [ "$(uname)" = "Darwin" ]; then
    stat -f %m "$path"
  else
    stat -c %Y "$path"
  fi
}

collab_pid_alive() {
  local pid="${1:-}"
  case "$pid" in
    ''|*[!0-9]*) return 1 ;;
  esac
  kill -0 "$pid" 2>/dev/null
}

collab_pid_command() {
  local pid="${1:?missing pid}"
  ps -p "$pid" -o command= 2>/dev/null || true
}

collab_is_bridge_pid() {
  local pid="${1:?missing pid}"
  local project="${2:?missing project}"
  local cmd
  cmd="$(collab_pid_command "$pid")"
  [ -n "$cmd" ] || return 1
  case "$cmd" in
    *agmsg-codex-bridge.sh*) ;;
    *) return 1 ;;
  esac
  case "$cmd" in
    *"$project"*) return 0 ;;
    *) return 1 ;;
  esac
}

collab_is_codex_launch_pid() {
  local pid="${1:?missing pid}"
  local project="${2:?missing project}"
  local cmd
  cmd="$(collab_pid_command "$pid")"
  [ -n "$cmd" ] || return 1
  case "$cmd" in
    *"$project"*) ;;
    *) return 1 ;;
  esac
  case "$cmd" in
    *launch-codex.sh*|*codex*) return 0 ;;
    *) return 1 ;;
  esac
}

collab_child_pids() {
  local pid="${1:?missing pid}"
  case "$pid" in
    ''|*[!0-9]*) return 0 ;;
  esac
  if command -v pgrep >/dev/null 2>&1; then
    pgrep -P "$pid" 2>/dev/null || true
  else
    ps -eo pid=,ppid= 2>/dev/null | awk -v ppid="$pid" '$2 == ppid { print $1 }'
  fi
}

collab_descendant_pids() {
  local pid="${1:?missing pid}"
  local child
  for child in $(collab_child_pids "$pid"); do
    collab_descendant_pids "$child"
    printf '%s\n' "$child"
  done
}

collab_kill_verified_tree() {
  local pid="${1:?missing pid}"
  local project="${2:?missing project}"
  local verifier="${3:?missing verifier}"
  case "$pid" in
    ''|*[!0-9]*) return 0 ;;
  esac
  collab_pid_alive "$pid" || return 0
  "$verifier" "$pid" "$project" || return 1

  local pids child i
  pids="$(collab_descendant_pids "$pid"; printf '%s\n' "$pid")"
  for child in $pids; do
    collab_pid_alive "$child" && kill "$child" 2>/dev/null || true
  done
  i=0
  while [ "$i" -lt 30 ] && collab_pid_alive "$pid"; do
    sleep 0.1
    i=$(( i + 1 ))
  done
  if collab_pid_alive "$pid"; then
    for child in $pids; do
      collab_pid_alive "$child" && kill -KILL "$child" 2>/dev/null || true
    done
  fi
}

collab_run_with_timeout() {
  local seconds="${1:?missing timeout seconds}"
  shift
  case "$seconds" in
    ''|*[!0-9]*|0) "$@"; return $? ;;
  esac
  if command -v timeout >/dev/null 2>&1; then
    timeout "$seconds" "$@"
  else
    perl -e 'alarm shift; exec @ARGV or die "exec failed: $!\n"' "$seconds" "$@"
  fi
}
