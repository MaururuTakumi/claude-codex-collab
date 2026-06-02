# claude-codex-collab

One-command onboarding for a Claude Code plus Codex autonomous collaboration workflow.

The goal is simple: in any project, run one init command and get a working setup where the human talks to Claude, Claude plans and reviews, and Codex executes implementation and tests. Agent coordination uses `agmsg`.

## Roles

- `claude`: planner, reviewer, final judgment owner, and browser-operations owner.
- `codex`: implementation, DB, API, CLI, tests, E2E, and local execution owner.
- `agmsg`: message transport between agents. Scripts are used directly; DB and team files are never edited by this project.

## Command

From this repository:

```sh
scripts/collab.sh init "/path/to/project"
```

Optional team override:

```sh
scripts/collab.sh init "/path/to/project" --team my-team
```

Expected init behavior:

1. Reuse `~/.agents/skills/agmsg` or install agmsg from `https://github.com/fujibee/agmsg`.
2. Join `claude` and `codex` to the project team.
3. Install a governance `CLAUDE.md` into the target project.
4. Create project-local state under `.claude-codex-collab/`.
5. Start the bundled bridge so agmsg messages can launch Codex automatically.
6. On the next Claude-to-Codex message, launch Codex in the project directory with the codex loop prompt.

Operational commands:

```sh
scripts/collab.sh status "/path/to/project"
scripts/collab.sh stop "/path/to/project"
scripts/collab.sh update
```

`update` refreshes the local agmsg install or checkout. It does not edit the
project-local `.claude-codex-collab/` state and does not require a project path.

## Governance

The generated `CLAUDE.md` enforces:

- Plan first, implementation second.
- Codex raises concerns before starting.
- Work starts only after Claude and Codex agree on the plan.
- Claude owns browser operations.
- Codex owns implementation and verification.
- Irreversible actions require human confirmation.
- Milestones and test evidence are reported through agmsg.

The Codex loop prompt also requires a three-agent loop:

1. Plan agent defines acceptance criteria.
2. Execute agent implements.
3. Evaluation agent checks the result and repeats the loop if criteria are not met.

## Bridge Protocol

v1 uses a bundled project-local process bridge. It does not require
`launchd`, `systemd`, or a central registry.

The bridge must:

1. Poll Codex's agmsg inbox with `inbox.sh`.
2. Save the received body to the project-local spool under
   `.claude-codex-collab/spool/`.
3. Pass that spooled payload directly into the Codex prompt.
4. Never force bridge-launched Codex to re-check `inbox.sh`.

For bridge-launched runs, the spooled payload is Codex's only task input.
Codex may read project files referenced by that payload, but it must not fetch a
second inbox message before starting.

Success and failure reporting are deliberately split:

- On success, Codex sends exactly one reply to Claude through agmsg:
  `send.sh TEAM codex claude "<message>"`.
- The bridge stores Codex's last-message file for logs/spool recovery only. It
  must not automatically send a success reply to Claude.
- Only when inbox/Codex execution fails may the bridge send Claude a redacted,
  actionable failure report through `send.sh`.

## Overrides

The installer and bridge are configured through environment variables and the
project-local `.claude-codex-collab/config.env` file:

- `COLLAB_AGMSG_DIR`: agmsg install/reuse directory. Defaults to
  `~/.agents/skills/agmsg`.
- `COLLAB_AGMSG_REF`: git ref used when cloning or updating agmsg. Defaults to
  `main`.
- `COLLAB_CODEX_BIN`: Codex executable. Defaults to `codex`.
- `COLLAB_CODEX_FLAGS`: flags passed to Codex. Defaults to the autonomous
  `codex exec ... --json` path used by the bridge.
- `COLLAB_BRIDGE_INTERVAL_SECONDS`: bridge polling interval.
- `COLLAB_BRIDGE_TIMEOUT_SECONDS`: Codex execution timeout.
- `COLLAB_BRIDGE_LOCK_TTL_SECONDS`: stale lock recovery threshold.

All `COLLAB_BRIDGE_*` values are bridge controls. Keep prompt bodies, inbox
payloads, tokens, and private text out of normal logs.

## Repository Layout

```text
claude-codex-collab/
  SKILL.md
  scripts/
  templates/
    CLAUDE.md.tmpl
    codex-loop-prompt.md
  bridge/
  test/
  install.sh
  README.md
  LICENSE
```

`agmsg` is not vendored. The installer should reuse an existing local install when possible, otherwise fetch `fujibee/agmsg`.

## Safety

This project must not perform public release, external sending, deletion, payment, production writes, or similar irreversible actions without human confirmation.

`gh repo create --public --source . --push` is a publish step and must only run after explicit human confirmation.

agmsg must be operated through its scripts, such as `join.sh`, `team.sh`,
`inbox.sh`, and `send.sh`. Do not directly edit agmsg DB, team, or config files.

## Status

This repository is being implemented toward the accepted v2 plan in `docs/PLAN.md`. Documentation and templates define the contract; scripts, bridge, and tests implement it.
