#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="$(cd "$TMP_BASE" && pwd -P)"
DEMO_ROOT="$(mktemp -d "$TMP_BASE/claude-codex-collab-demo.XXXXXX")"
PROJECT_DIR="$DEMO_ROOT/empty-project"
AGMSG_DIR="$DEMO_ROOT/fake-agmsg"
AGMSG_STATE="$DEMO_ROOT/agmsg-state"
CODEX_BIN="$DEMO_ROOT/stub-codex"
CODEX_STATE="$DEMO_ROOT/codex-state"
TEAM="demo-team"

cleanup() {
  "$ROOT/scripts/collab.sh" stop "$PROJECT_DIR" >/dev/null 2>&1 || true
  if [ "${KEEP_DEMO:-0}" != "1" ]; then
    rm -rf "$DEMO_ROOT"
  else
    printf 'kept demo root: %s\n' "$DEMO_ROOT"
  fi
}
trap cleanup EXIT

log() {
  printf '\n$ %s\n' "$*"
}

make_fake_agmsg() {
  mkdir -p "$AGMSG_DIR/scripts" "$AGMSG_STATE"

  cat > "$AGMSG_DIR/scripts/join.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$FAKE_AGMSG_STATE"
printf 'join team=%s agent=%s type=%s project=%s\n' "$1" "$2" "$3" "$4" >> "$FAKE_AGMSG_STATE/join.log"
echo "Joined team $1 as $2"
EOF

  cat > "$AGMSG_DIR/scripts/inbox.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$FAKE_AGMSG_STATE"
queue="$FAKE_AGMSG_STATE/inbox.$1.$2"
if [ ! -s "$queue" ]; then
  [ "${3:-}" = "--quiet" ] && exit 0
  echo "No new messages."
  exit 0
fi
cat "$queue"
: > "$queue"
EOF

  cat > "$AGMSG_DIR/scripts/send.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$FAKE_AGMSG_STATE"
if [ "$3" = "codex" ]; then
  queue="$FAKE_AGMSG_STATE/inbox.$1.codex"
  cat > "$queue" <<MSG
1 new message(s):

  [2026-06-08T00:00:00Z] $2: $4

MSG
  echo "Sent to codex in team $1"
  exit 0
fi
{
  printf 'team=%s\nfrom=%s\nto=%s\nbody<<EOF\n%s\nEOF\n---\n' "$1" "$2" "$3" "$4"
} >> "$FAKE_AGMSG_STATE/sent.log"
echo "Sent to $3 in team $1"
EOF

  cat > "$AGMSG_DIR/scripts/team.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "team: ${1:-}"
EOF

  chmod +x "$AGMSG_DIR"/scripts/*.sh
}

make_stub_codex() {
  mkdir -p "$CODEX_STATE"
  cat > "$CODEX_BIN" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$STUB_CODEX_STATE"
prompt="$(cat)"
printf '%s\n' "$prompt" > "$STUB_CODEX_STATE/prompt.log"
last=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o|--output-last-message) last="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
reply="codex demo reply: received Claude's plan and would execute the agreed scoped task."
"$COLLAB_AGMSG_DIR/scripts/send.sh" "$COLLAB_TEAM" "${COLLAB_CODEX_AGENT:-codex}" "${COLLAB_CLAUDE_AGENT:-claude}" "$reply" >/dev/null
[ -n "$last" ] && printf '%s\n' "$reply" > "$last"
printf '{"event":"done"}\n'
EOF
  chmod +x "$CODEX_BIN"
}

wait_for_reply() {
  local sent="$AGMSG_STATE/sent.log"
  local i=0
  while [ "$i" -lt 50 ]; do
    if [ -s "$sent" ]; then
      sed -n '/^body<<EOF$/,/^EOF$/p' "$sent" | sed '1d;$d'
      return 0
    fi
    sleep 0.2
    i=$(( i + 1 ))
  done
  echo "Timed out waiting for Codex reply" >&2
  return 1
}

make_fake_agmsg
make_stub_codex
mkdir -p "$PROJECT_DIR"

export FAKE_AGMSG_STATE="$AGMSG_STATE"
export STUB_CODEX_STATE="$CODEX_STATE"

log "scripts/collab.sh init \"$PROJECT_DIR\" --team \"$TEAM\""
COLLAB_AGMSG_DIR="$AGMSG_DIR" \
COLLAB_CODEX_BIN="$CODEX_BIN" \
COLLAB_BRIDGE_INTERVAL_SECONDS=1 \
"$ROOT/scripts/collab.sh" init "$PROJECT_DIR" --team "$TEAM"

log "agmsg send claude -> codex"
"$AGMSG_DIR/scripts/send.sh" "$TEAM" claude codex "Plan agreed. Please inspect the project and reply with a concise demo status."

log "waiting for codex auto reply"
wait_for_reply

log "scripts/collab.sh stop \"$PROJECT_DIR\""
"$ROOT/scripts/collab.sh" stop "$PROJECT_DIR"
