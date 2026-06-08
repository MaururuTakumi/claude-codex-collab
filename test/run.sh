#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="$(cd "$TMP_BASE" && pwd -P)"
TMP_ROOT="$(mktemp -d "$TMP_BASE/claude-codex-collab.XXXXXX")"
PASS_COUNT=0

cleanup() {
  if [ -n "${CURRENT_PROJECT:-}" ] && [ -d "$CURRENT_PROJECT/.claude-codex-collab" ]; then
    "$ROOT/scripts/collab.sh" stop "$CURRENT_PROJECT" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  PASS_COUNT=$(( PASS_COUNT + 1 ))
  echo "ok $PASS_COUNT - $*"
}

assert_file() {
  [ -f "$1" ] || fail "expected file: $1"
}

assert_dir() {
  [ -d "$1" ] || fail "expected directory: $1"
}

assert_contains() {
  local file="$1"
  local needle="$2"
  grep -F -- "$needle" "$file" >/dev/null || fail "expected $file to contain: $needle"
}

assert_not_contains() {
  local file="$1"
  local needle="$2"
  if [ -f "$file" ] && grep -F -- "$needle" "$file" >/dev/null; then
    fail "expected $file not to contain: $needle"
  fi
}

assert_send_count() {
  local file="$1"
  local expected="$2"
  local actual
  actual="$(grep -c '^body<<EOF$' "$file" 2>/dev/null || true)"
  [ "$actual" = "$expected" ] || fail "expected $expected send(s), got $actual"
}

wait_for_file() {
  local file="$1"
  local i=0
  while [ "$i" -lt 50 ]; do
    [ -f "$file" ] && return 0
    sleep 0.1
    i=$(( i + 1 ))
  done
  fail "timed out waiting for file: $file"
}

make_fake_agmsg() {
  local dir="$1"
  mkdir -p "$dir/scripts"
  cat > "$dir/scripts/join.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$FAKE_AGMSG_STATE"
printf 'join|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >> "$FAKE_AGMSG_STATE/join.log"
echo "Joined team $1 as $2"
EOF
  cat > "$dir/scripts/inbox.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$FAKE_AGMSG_STATE"
queue="$FAKE_AGMSG_STATE/inbox.$1.$2"
if [ ! -s "$queue" ]; then
  if [ "${3:-}" = "--quiet" ]; then
    exit 0
  fi
  echo "No new messages."
  exit 0
fi
cat "$queue"
: > "$queue"
EOF
  cat > "$dir/scripts/send.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$FAKE_AGMSG_STATE"
{
  printf 'team=%s\nfrom=%s\nto=%s\nbody<<EOF\n%s\nEOF\n---\n' "$1" "$2" "$3" "$4"
} >> "$FAKE_AGMSG_STATE/sent.log"
echo "Sent to $3 in team $1"
EOF
  cat > "$dir/scripts/team.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "team: ${1:-}"
EOF
  chmod +x "$dir"/scripts/*.sh
}

make_stub_codex() {
  local path="$1"
  cat > "$path" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$STUB_CODEX_STATE"
printf '%s\n' "$*" >> "$STUB_CODEX_STATE/args.log"
prompt="$(cat)"
printf '%s\n' "$prompt" > "$STUB_CODEX_STATE/prompt.log"
last=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o|--output-last-message) last="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
if [ "${STUB_CODEX_FAIL:-0}" = "1" ]; then
  echo "stub codex failed" >&2
  exit 42
fi
if [ "${STUB_CODEX_SLEEP:-0}" != "0" ]; then
  printf '%s\n' "$$" > "$STUB_CODEX_STATE/pid"
  sleep "$STUB_CODEX_SLEEP"
fi
[ -n "$last" ] || exit 43
if [ -n "${COLLAB_AGMSG_DIR:-}" ] && [ -n "${COLLAB_TEAM:-}" ]; then
  "$COLLAB_AGMSG_DIR/scripts/send.sh" \
    "$COLLAB_TEAM" "${COLLAB_CODEX_AGENT:-codex}" "${COLLAB_CLAUDE_AGENT:-claude}" \
    "codex reply from stub" >/dev/null
fi
printf '%s\n' "codex reply from stub" > "$last"
printf '{"event":"done"}\n'
EOF
  chmod +x "$path"
}

new_fixture() {
  local name="$1"
  FIXTURE_DIR="$TMP_ROOT/$name"
  FAKE_AGMSG_DIR="$FIXTURE_DIR/fake-agmsg"
  FAKE_AGMSG_STATE="$FIXTURE_DIR/agmsg-state"
  STUB_CODEX="$FIXTURE_DIR/stub-codex"
  STUB_CODEX_STATE="$FIXTURE_DIR/codex-state"
  CURRENT_PROJECT="$FIXTURE_DIR/project with spaces"
  mkdir -p "$FIXTURE_DIR" "$FAKE_AGMSG_STATE" "$STUB_CODEX_STATE"
  make_fake_agmsg "$FAKE_AGMSG_DIR"
  make_stub_codex "$STUB_CODEX"
  export FAKE_AGMSG_STATE STUB_CODEX_STATE
}

run_init() {
  COLLAB_AGMSG_DIR="$FAKE_AGMSG_DIR" \
  COLLAB_CODEX_BIN="$STUB_CODEX" \
  COLLAB_BRIDGE_INTERVAL_SECONDS=1 \
  "$ROOT/scripts/collab.sh" init "$CURRENT_PROJECT" --team "team with spaces" --no-start >/dev/null
}

test_syntax() {
  local file
  for file in "$ROOT"/scripts/*.sh "$ROOT"/bridge/*.sh "$ROOT"/examples/*.sh "$ROOT"/test/run.sh "$ROOT"/install.sh; do
    bash -n "$file"
  done
  if command -v shellcheck >/dev/null 2>&1; then
    shellcheck "$ROOT"/scripts/*.sh "$ROOT"/bridge/*.sh "$ROOT"/examples/*.sh "$ROOT"/test/run.sh "$ROOT"/install.sh
  fi
  pass "bash syntax and optional shellcheck"
}

test_init_idempotent_spaces() {
  new_fixture init
  run_init
  assert_dir "$CURRENT_PROJECT/.claude-codex-collab/run"
  assert_dir "$CURRENT_PROJECT/.claude-codex-collab/logs"
  assert_dir "$CURRENT_PROJECT/.claude-codex-collab/spool"
  assert_file "$CURRENT_PROJECT/.claude-codex-collab/config.env"
  assert_file "$CURRENT_PROJECT/CLAUDE.md"
  assert_contains "$CURRENT_PROJECT/.claude-codex-collab/config.env" "COLLAB_TEAM='team with spaces'"
  assert_contains "$CURRENT_PROJECT/CLAUDE.md" 'agmsg team: `team with spaces`'
  assert_contains "$FAKE_AGMSG_STATE/join.log" "join|team with spaces|claude|claude-code|$CURRENT_PROJECT"
  assert_contains "$FAKE_AGMSG_STATE/join.log" "join|team with spaces|codex|codex|$CURRENT_PROJECT"
  printf '\nmanual marker\n' >> "$CURRENT_PROJECT/CLAUDE.md"
  run_init
  assert_contains "$CURRENT_PROJECT/CLAUDE.md" "manual marker"
  pass "init handles spaces, team override, joins, and idempotent CLAUDE.md"
}

test_bridge_success_secret_safe() {
  new_fixture success
  run_init
  cat > "$FAKE_AGMSG_STATE/inbox.team with spaces.codex" <<'EOF'
1 new message(s):

  [2026-06-03T00:00:00Z] claude: implement the agreed task. SECRET_TOKEN=abc123

EOF
  COLLAB_AGMSG_DIR="$FAKE_AGMSG_DIR" \
  "$ROOT/scripts/collab.sh" run-once "$CURRENT_PROJECT" >/dev/null
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "body<<EOF"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "codex reply from stub"
  assert_send_count "$FAKE_AGMSG_STATE/sent.log" 1
  assert_contains "$STUB_CODEX_STATE/args.log" "-C"
  assert_contains "$STUB_CODEX_STATE/args.log" "$CURRENT_PROJECT"
  assert_contains "$STUB_CODEX_STATE/prompt.log" "team with spaces"
  assert_contains "$STUB_CODEX_STATE/prompt.log" "$FAKE_AGMSG_DIR/scripts/send.sh"
  assert_not_contains "$STUB_CODEX_STATE/prompt.log" "{{AGMSG_DIR}}"
  assert_contains "$STUB_CODEX_STATE/prompt.log" "Do not run inbox.sh again"
  assert_not_contains "$STUB_CODEX_STATE/prompt.log" "Before doing anything else, check the codex inbox"
  grep -F -- "SECRET_TOKEN=abc123" "$CURRENT_PROJECT/.claude-codex-collab/spool/"* >/dev/null \
    || fail "expected raw inbox spool to contain the message body"
  assert_not_contains "$CURRENT_PROJECT/.claude-codex-collab/logs/bridge.log" "SECRET_TOKEN=abc123"
  assert_not_contains "$CURRENT_PROJECT/.claude-codex-collab/logs/bridge.log" "sent reply"
  pass "bridge spools inbox, launches codex, avoids inbox recheck, and does not double-send"
}

test_bridge_failure_report() {
  new_fixture failure
  run_init
  cat > "$FAKE_AGMSG_STATE/inbox.team with spaces.codex" <<'EOF'
1 new message(s):

  [2026-06-03T00:00:00Z] claude: run failing task with SECRET_TOKEN=def456

EOF
  set +e
  COLLAB_AGMSG_DIR="$FAKE_AGMSG_DIR" \
  STUB_CODEX_FAIL=1 \
  "$ROOT/scripts/collab.sh" run-once "$CURRENT_PROJECT" >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -ne 0 ] || fail "expected run-once to fail when codex fails"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "codex bridge failed"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "reason=codex_exit"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "exit=42"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "inbox=.claude-codex-collab/spool/inbox-"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "prompt=.claude-codex-collab/spool/prompt-"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "stderr=.claude-codex-collab/run/codex-stderr-"
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "Action: fix the local cause"
  grep -F -- "stub codex failed" "$CURRENT_PROJECT/.claude-codex-collab/run/"/codex-stderr-*.log >/dev/null \
    || fail "expected codex stderr to be preserved"
  assert_not_contains "$FAKE_AGMSG_STATE/sent.log" "SECRET_TOKEN=def456"
  assert_not_contains "$CURRENT_PROJECT/.claude-codex-collab/logs/bridge.log" "SECRET_TOKEN=def456"
  pass "bridge preserves stderr and reports actionable failure without leaking message body"
}

test_stale_lock_recovery() {
  new_fixture stale
  export COLLAB_BRIDGE_LOCK_TTL_SECONDS=0
  run_init
  unset COLLAB_BRIDGE_LOCK_TTL_SECONDS
  mkdir -p "$CURRENT_PROJECT/.claude-codex-collab/run/bridge.lock"
  printf '999999\n' > "$CURRENT_PROJECT/.claude-codex-collab/run/bridge.lock/pid"
  cat > "$FAKE_AGMSG_STATE/inbox.team with spaces.codex" <<'EOF'
1 new message(s):

  [2026-06-03T00:00:00Z] claude: stale lock recovery

EOF
  "$ROOT/scripts/collab.sh" run-once "$CURRENT_PROJECT" >/dev/null
  assert_contains "$FAKE_AGMSG_STATE/sent.log" "codex reply from stub"
  assert_not_contains "$CURRENT_PROJECT/.claude-codex-collab/logs/bridge.log" "run-once skipped active lock"
  pass "stale lock recovery allows run-once"
}

test_status_stop() {
  new_fixture lifecycle
  run_init
  "$ROOT/scripts/collab.sh" start "$CURRENT_PROJECT" >/dev/null
  sleep 0.5
  "$ROOT/scripts/collab.sh" status "$CURRENT_PROJECT" > "$FIXTURE_DIR/status-running.txt"
  assert_contains "$FIXTURE_DIR/status-running.txt" "bridge: running"
  "$ROOT/scripts/collab.sh" stop "$CURRENT_PROJECT" >/dev/null
  "$ROOT/scripts/collab.sh" status "$CURRENT_PROJECT" > "$FIXTURE_DIR/status-stopped.txt"
  assert_contains "$FIXTURE_DIR/status-stopped.txt" "disabled: true"
  rm -f "$CURRENT_PROJECT/.claude-codex-collab/.collab-disabled"
  touch "$CURRENT_PROJECT/.bridge-disabled"
  "$ROOT/scripts/collab.sh" status "$CURRENT_PROJECT" > "$FIXTURE_DIR/status-root-disabled.txt"
  assert_contains "$FIXTURE_DIR/status-root-disabled.txt" "disabled: true"
  pass "status and stop manage only the project bridge"
}

test_stop_cleans_inflight_codex() {
  new_fixture inflight
  run_init
  cat > "$FAKE_AGMSG_STATE/inbox.team with spaces.codex" <<'EOF'
1 new message(s):

  [2026-06-03T00:00:00Z] claude: long running task

EOF
  STUB_CODEX_SLEEP=30 "$ROOT/scripts/collab.sh" start "$CURRENT_PROJECT" >/dev/null
  wait_for_file "$CURRENT_PROJECT/.claude-codex-collab/run/codex.pid"
  local codex_pid
  codex_pid="$(cat "$CURRENT_PROJECT/.claude-codex-collab/run/codex.pid")"
  "$ROOT/scripts/collab.sh" stop "$CURRENT_PROJECT" >/dev/null
  local i=0
  while [ "$i" -lt 30 ] && kill -0 "$codex_pid" 2>/dev/null; do
    sleep 0.1
    i=$(( i + 1 ))
  done
  if kill -0 "$codex_pid" 2>/dev/null; then
    fail "expected in-flight codex process to be stopped"
  fi
  assert_contains "$CURRENT_PROJECT/.claude-codex-collab/logs/bridge.log" "stopped in-flight codex"
  pass "stop cleans up in-flight codex with pidfile/cmdline verification"
}

test_stop_skips_unverified_pid() {
  new_fixture unverified
  run_init
  sleep 30 &
  local unrelated_pid=$!
  printf '%s\n' "$unrelated_pid" > "$CURRENT_PROJECT/.claude-codex-collab/run/codex.pid"
  "$ROOT/scripts/collab.sh" stop "$CURRENT_PROJECT" >/dev/null
  if ! kill -0 "$unrelated_pid" 2>/dev/null; then
    fail "unverified unrelated process was killed"
  fi
  kill "$unrelated_pid" 2>/dev/null || true
  wait "$unrelated_pid" 2>/dev/null || true
  assert_contains "$CURRENT_PROJECT/.claude-codex-collab/logs/bridge.log" "skip codex cleanup unverified"
  pass "stop skips unverified codex pidfile targets"
}

test_update_reuses_fake_agmsg() {
  new_fixture update
  COLLAB_AGMSG_DIR="$FAKE_AGMSG_DIR" "$ROOT/scripts/collab.sh" update >/dev/null
  run_init
  SECRET_TOKEN=doctor-secret "$ROOT/scripts/collab.sh" doctor "$CURRENT_PROJECT" > "$FIXTURE_DIR/doctor.txt"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK project config: found"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK bash command: available"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK sqlite3 command: available"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK git command: available"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK codex binary: available"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK agmsg scripts: join.sh inbox.sh send.sh team.sh executable"
  assert_contains "$FIXTURE_DIR/doctor.txt" "OK bridge state: stopped"
  assert_not_contains "$FIXTURE_DIR/doctor.txt" "doctor-secret"

  set +e
  COLLAB_CODEX_BIN="$FIXTURE_DIR/missing-codex" \
    "$ROOT/scripts/collab.sh" doctor "$CURRENT_PROJECT" > "$FIXTURE_DIR/doctor-missing-codex.txt" 2>&1
  rc=$?
  set -e
  [ "$rc" -ne 0 ] || fail "expected doctor to fail when COLLAB_CODEX_BIN points to a missing executable"
  assert_contains "$FIXTURE_DIR/doctor-missing-codex.txt" "MISSING codex binary:"
  assert_contains "$FIXTURE_DIR/doctor-missing-codex.txt" "Hint: install Codex or set COLLAB_CODEX_BIN"
  assert_contains "$FIXTURE_DIR/doctor-missing-codex.txt" "OK agmsg scripts:"

  rm -f "$FAKE_AGMSG_DIR/scripts/send.sh"
  set +e
  "$ROOT/scripts/collab.sh" doctor "$CURRENT_PROJECT" > "$FIXTURE_DIR/doctor-missing-agmsg.txt" 2>&1
  rc=$?
  set -e
  [ "$rc" -ne 0 ] || fail "expected doctor to fail when a required agmsg script is missing"
  assert_contains "$FIXTURE_DIR/doctor-missing-agmsg.txt" "MISSING agmsg scripts: missing send.sh"
  assert_contains "$FIXTURE_DIR/doctor-missing-agmsg.txt" "Hint: run scripts/collab.sh init"
  assert_contains "$FIXTURE_DIR/doctor-missing-agmsg.txt" "OK codex binary: available"
  pass "update reuses existing agmsg directory and doctor checks prerequisites"
}

test_syntax
test_init_idempotent_spaces
test_bridge_success_secret_safe
test_bridge_failure_report
test_stale_lock_recovery
test_status_stop
test_stop_cleans_inflight_codex
test_stop_skips_unverified_pid
test_update_reuses_fake_agmsg

echo "PASS: $PASS_COUNT checks"
