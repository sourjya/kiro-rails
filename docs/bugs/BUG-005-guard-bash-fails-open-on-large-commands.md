# BUG-005: session-isolation guard fails open on large multi-line commands

| Field | Value |
|---|---|
| ID | BUG-005 |
| Ticket | KRL-87 |
| Severity | Moderate (a safety control could be bypassed by command size) |
| Status | FIXED |
| Found | 2026-12-12, variant search for chokepoint CP-003 (KRL-72) |
| Fixed | 2026-12-12 |

## Description

`scripts/claude-guard-bash.sh` (exported as `.claude/hooks/guard-bash.sh`) blocks git commands that reach
outside the project root. It ran `printf '%s' "$CLEAN" | grep -qE '<pattern>'` with `set -o pipefail`. For a
large multi-line command whose match comes early, `grep -q` exits at the match while `printf` is still
writing. `printf` gets SIGPIPE, `pipefail` makes the `if` false, and the guard allowed the command.

## Reproduction

A command of about 400 KB: `git -C /elsewhere/repo status` followed by 40,000 lines of `echo`. On the old guard
the hook exits 0 (allowed). Small commands were blocked correctly.

## Root cause

Early-exit reader in a `pipefail` pipeline (same class as CP-003). It needs many lines after the match: grep reads
a whole line before matching, so one long line never leaves input unread.

## Fix

Read the command through here-strings (`grep -qE '...' <<<"$CLEAN"`), which have no pipe to break. Same change for
the absolute-path scan. Files: `scripts/claude-guard-bash.sh`, `.claude/hooks/guard-bash.sh` (regenerated).

## Regression tests

`tests/unit/test_claude_guard_bash.sh`:
- Negative (failed on the old guard): large multi-line command with an outside `git -C`; large multi-line command
  with a destructive git on an outside path. Both must be blocked.
- Positive: small outside `git -C` blocked; large harmless command allowed; small harmless git allowed.

Test-harness note (CP-005): the first version built the event with `jq --arg`, which fails for a 200 KB value
("Argument list too long") and gave an empty event, and used a single-line filler. Both hid the behaviour; fixed
before the RED/GREEN proof.

## Variant search

Checked every `| grep -q` in `scripts/*.sh` and `scripts/lib/*.sh`: `bug-scribe.sh`, `export-to-claude.sh`,
`git-commit-push.sh`, `governance-inventory.sh` and `push-cadence-guard.sh` feed short single values, which cannot
leave unread input. `branch-check.sh` was fixed in KRL-72 (CP-003). Found 0 more instances.
