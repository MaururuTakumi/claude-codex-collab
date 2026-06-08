# claude-codex-collab

Turn a project into a Claude Code + Codex collaboration loop: Claude plans and
reviews, Codex implements and tests, and `agmsg` carries the handoff.

One install gives any repository a repeatable operating contract, project-local
bridge, and command path for autonomous Codex execution after Claude plan
agreement.

## Quickstart

```sh
git clone https://github.com/MaururuTakumi/claude-codex-collab.git
cd claude-codex-collab
bash install.sh
```

Then start a new Claude Code session in your target project and run:

```text
/claude-codex-collab
```

You can also initialize directly from this repository:

```sh
scripts/collab.sh init "/path/to/project"
```

## Requirements

- `codex` CLI installed and logged in. The bridge launches Codex
  non-interactively, so a missing login will block execution.
- `bash`, `sqlite3`, and `git`.
- `agmsg` scripts. `init` reuses `~/.agents/skills/agmsg` when present, or
  installs from `https://github.com/fujibee/agmsg`.
- macOS is tested. Linux is best-effort and uses portable fallbacks where
  practical.

Check local prerequisites with:

```sh
scripts/collab.sh doctor "/path/to/project"
```

## WARNING: Safety / Power

This tool starts `codex exec` with approval and sandbox bypass flags:

```text
--dangerously-bypass-approvals-and-sandbox
```

That means an autonomous agent can edit files and run commands on your machine
inside the project it is launched for. Use it only in repositories where you are
comfortable with that level of local execution.

To stop a running project bridge:

```sh
scripts/collab.sh stop "/path/to/project"
```

You can also disable the bridge by creating this project-local file:

```sh
touch "/path/to/project/.bridge-disabled"
```

The bridge state is scoped to the target project under
`.claude-codex-collab/`. Public release, external sending, deletion, payment,
production writes, or similar irreversible actions still require human
confirmation.

## Status

v1 is working and E2E verified. `test/run.sh` currently reports
`9 checks PASS`.

Demo asset placeholders:

- GIF: `docs/assets/demo.gif` (to be recorded)
- asciinema: `docs/assets/demo.cast` (optional)
- transcript: `examples/demo.sh`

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

`doctor` checks the local prerequisites and project bridge state without
printing secrets:

```sh
scripts/collab.sh doctor "/path/to/project"
```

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

## Linux Portability

The scripts avoid `sed -i` and use a Darwin/Linux `stat` wrapper. Codex
execution timeouts prefer GNU `timeout` when present and fall back to Perl.
`mktemp` usage follows the portable template form used by macOS and common
Linux distributions.

This project is developed and verified on macOS. Linux support is best-effort;
run `scripts/collab.sh doctor` and `test/run.sh` on the target machine before
depending on it.

## Repository Layout

```text
claude-codex-collab/
  SKILL.md
  scripts/
  templates/
    CLAUDE.md.tmpl
    codex-loop-prompt.md
  bridge/
  examples/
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

## Planning History

Historical planning material lives under `docs/`. The active repository status
is the v1 working state described at the top of this README.
