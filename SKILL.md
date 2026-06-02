---
name: claude-codex-collab
description: Use when a user wants to initialize or operate a Claude Code plus Codex autonomous collaboration workflow in a project, with agmsg coordination, Claude as planner/reviewer, Codex as execution agent, and a one-command onboarding path.
---

# Claude-Codex Collab

Use this skill when the user wants any project to run with:

- Claude Code as the plan, review, and browser-operation owner.
- Codex as the implementation, API, DB, CLI, and test execution owner.
- agmsg as the only cross-agent messaging channel.
- A strict plan-agreement gate before implementation.

## Core Contract

1. Claude owns intent digestion, planning, review, and final judgment.
2. Codex owns execution after plan agreement: code, DB, API, CLI, tests, and E2E checks.
3. Browser operations belong to Claude unless the human explicitly changes the assignment.
4. Before implementation, Claude writes a plan and Codex raises concerns; work starts only after agreement.
5. Irreversible actions require human confirmation: public release, external sending, deletion, payment, production writes, and similar operations.
6. agmsg must be used through scripts only. Do not read or edit agmsg DB, team, or config files directly.

## One-Command Onboarding

Run the dispatcher from this skill directory:

```sh
scripts/collab.sh init [PROJECT_DIR] [--team TEAM_NAME]
```

Expected behavior:

1. Reuse `~/.agents/skills/agmsg` when present; otherwise install agmsg from `https://github.com/fujibee/agmsg`.
2. Create or reuse an agmsg team. The default team name is the project directory basename; `--team` overrides it.
3. Join `claude` and `codex` to the team using agmsg scripts.
4. Copy `templates/CLAUDE.md.tmpl` into the target project as `CLAUDE.md`.
5. Save project-local state under `.claude-codex-collab/`.
6. Start the bundled process bridge so new agmsg messages can launch Codex without human interaction.
7. Launch Codex in the same project directory with the loop prompt in `templates/codex-loop-prompt.md` when the next Claude-to-Codex message arrives.

Use `status`, `stop`, and `update` for operations:

```sh
scripts/collab.sh status [PROJECT_DIR]
scripts/collab.sh stop [PROJECT_DIR]
scripts/collab.sh update
```

`update` refreshes the local agmsg install/checkout. It honors
`COLLAB_AGMSG_DIR` and `COLLAB_AGMSG_REF` and does not require a project path.

## Operating Loop

When active, keep the flow tight:

1. Claude receives the human request.
2. Claude writes or updates the plan and sends Codex a scoped task through agmsg.
3. The bridge reads Codex's inbox with `inbox.sh`, saves the body in the
   project-local spool, and passes that payload directly into the Codex prompt.
4. Bridge-launched Codex treats the spooled payload as the only task input,
   reads the project `CLAUDE.md` and referenced plan/files, then executes only
   agreed work. It must not re-check `inbox.sh` at startup.
5. Codex sends one success reply to Claude through agmsg.
6. Claude evaluates against the plan and either requests another loop or reports completion to the human.

If Codex finds ambiguity, scope conflict, missing plan agreement, or an irreversible action, it must report the blocker to Claude and stop instead of guessing.

## Codex Launch Guidance

The v1 launch path should prefer:

```sh
codex exec -C "$project" \
  --skip-git-repo-check \
  --dangerously-bypass-approvals-and-sandbox \
  --dangerously-bypass-hook-trust \
  -o "$last_msg" \
  --json -
```

Implementation scripts may override the binary or flags with:

- `COLLAB_CODEX_BIN`
- `COLLAB_CODEX_FLAGS`

agmsg install/update behavior may be overridden with:

- `COLLAB_AGMSG_DIR`
- `COLLAB_AGMSG_REF`

Bridge behavior may be overridden with `COLLAB_BRIDGE_*`, including:

- `COLLAB_BRIDGE_INTERVAL_SECONDS`
- `COLLAB_BRIDGE_TIMEOUT_SECONDS`
- `COLLAB_BRIDGE_LOCK_TTL_SECONDS`

Keep prompts and message bodies out of normal logs. Store raw inbox content only
in the project-local spool when needed for execution or failure recovery.

## Bridge Requirements

The bridge is a project-local process bridge, not a central registry in v1.
No `launchd` or `systemd` service is required for v1.

Required behavior:

- Single instance per project using lockdir, pidfile, cmdline verification, and stale-lock recovery.
- Portable timeout wrapper for Codex execution.
- Project-local state only: `.claude-codex-collab/{config.env,run/,logs/,spool/}`.
- Receive with `inbox.sh`, save the body in the project-local spool, and pass
  that spooled payload directly to the Codex prompt.
- Do not force bridge-launched Codex to re-check `inbox.sh`.
- Secret-safe logging. Do not dump full prompts, tokens, or message bodies to logs.
- On success, Codex sends exactly one reply to Claude through `send.sh`; the
  bridge only saves Codex's last-message for logs/spool recovery and must not
  auto-send a success reply.
- On inbox/Codex execution failure, the bridge sends Claude a redacted,
  actionable failure report through `send.sh` instead of silently dropping the
  message.
- `stop` must clean up only verified bridge processes for the target project.

## Validation

Before calling setup work complete, verify at least:

- Fresh project onboarding creates the team, joins both agents, writes `CLAUDE.md`, and starts bridge state.
- Re-running init is idempotent.
- A Claude-to-Codex agmsg message causes Codex to run and reply without human operation.
- `status` and `stop` behave correctly.
- Spaces in project paths work.
- Failure reporting, stale-lock recovery, and secret redaction work.

Use dependency-free shell tests where possible. Run `shellcheck` only when it is installed.
