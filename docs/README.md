# claude-codex-collab docs

This directory documents the accepted operating contract for the v1 process
bridge and Codex loop prompt.

## v1 Bridge Contract

v1 is a process bridge, not a `launchd` or `systemd` service. `init` starts the
bundled bridge for a single project, and project state stays under:

```text
.claude-codex-collab/
  config.env
  run/
  logs/
  spool/
```

The bridge polls agmsg with `inbox.sh`, writes the received body to the
project-local spool, and passes that spooled payload directly to Codex. A
bridge-launched Codex run must not be told to check `inbox.sh` again; the
spooled payload is the only task input for that run.

## Reply Ownership

Success replies belong to Codex. After completing the scoped work, Codex sends
one concise result to Claude with:

```sh
~/.agents/skills/agmsg/scripts/send.sh TEAM codex claude "<message>"
```

The bridge may save Codex's last-message file for log, spool, or recovery
purposes, but it does not automatically send successful Codex output to Claude.

Failure reports belong to the bridge only when the bridge cannot complete inbox
or Codex execution. Those reports must be redacted and actionable: include the
job id, failing step, exit reason, and where to inspect local redacted logs or
spool files. Do not include raw prompts, tokens, secrets, or full private
message bodies.

## Commands

```sh
scripts/collab.sh init "/path/to/project" [--team TEAM]
scripts/collab.sh start "/path/to/project"
scripts/collab.sh status "/path/to/project"
scripts/collab.sh stop "/path/to/project"
scripts/collab.sh run-once "/path/to/project"
scripts/collab.sh update
```

`update` refreshes the local agmsg checkout/install used by this skill. It uses
`COLLAB_AGMSG_DIR` and `COLLAB_AGMSG_REF` when provided, and it does not require
a project path.

## Overrides

- `COLLAB_AGMSG_DIR`: agmsg install or reuse directory.
- `COLLAB_AGMSG_REF`: agmsg git ref for clone/update.
- `COLLAB_CODEX_BIN`: Codex binary path or name.
- `COLLAB_CODEX_FLAGS`: Codex command flags used by the launcher.
- `COLLAB_BRIDGE_INTERVAL_SECONDS`: polling interval.
- `COLLAB_BRIDGE_TIMEOUT_SECONDS`: Codex run timeout.
- `COLLAB_BRIDGE_LOCK_TTL_SECONDS`: stale lock recovery TTL.

The broader `COLLAB_BRIDGE_*` family is reserved for bridge behavior. Persisted
project values live in `.claude-codex-collab/config.env`.

## Safety Rules

Use agmsg only through scripts. Do not directly edit its DB, team files, or
config files.

Logging must be secret-safe. Normal logs can mention job ids, step names,
redacted status, paths, and exit codes; they must not dump inbox payloads,
prompts, tokens, API keys, or private message bodies.
