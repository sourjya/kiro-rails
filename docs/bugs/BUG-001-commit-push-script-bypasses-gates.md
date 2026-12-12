# BUG-001: Standard commit script bypassed git hooks and pushed main directly

## Metadata

| Field | Value |
|-------|-------|
| **ID** | BUG-001 |
| **Ticket** | KRL-58 |
| **Severity** | High |
| **Status** | FIXED (pending merge) |
| **Category** | Gate bypass / branch protection |
| **File** | `scripts/git-commit-push.sh` |
| **Reported** | 2026-12-12 |
| **Fixed** | 2026-12-12 |
| **Branch** | `fix/bug-001-commit-push-bypass` |

## Problem

`git-and-focus-discipline.md` Part 4 tells every agent that "all git operations MUST
use the scripts in `scripts/`" and lists `git-commit-push.sh` as the commit script.
That script:

1. ran `git add -A`, committing every untracked or unrelated file in the tree;
2. ran `git commit --no-verify`, skipping pre-commit and commit-msg hooks (including the Tier 1 security check);
3. checked out `main` and merged the feature branch locally, with no pull request or CI;
4. ran `git push origin main --no-verify`, pushing the protected branch directly and skipping pre-push hooks.

Because the installers copy the script into every project, this was the documented
default for every adopter of Kiro Rails.

## Reproduction

1. In any repo with Kiro Rails installed and a pre-commit hook, create `feat/x`, change a file, add an untracked file.
2. Run `bash scripts/git-commit-push.sh "feat: x"`.
3. Observe: the hook did not run, the untracked file was committed, `main` moved locally and on `origin`.

Automated in `tests/unit/test_git_commit_push.sh` (all 10 tests fail on the old script).

## Root Cause

The script was written as a convenience "ship it" helper before the governance rules
it now contradicts (no commits to `main`, No Self-Override, PR + CI pipeline) existed,
and steering kept pointing at it without anyone re-reading what it did. No test
covered it.

## Solution

`git-commit-push.sh` now:

- commits only already-staged changes (never stages on its own);
- refuses on `main`, `master` or a detached HEAD;
- runs every git hook (no `--no-verify`);
- with `--push`, pushes only the current branch with `-u origin <branch>`;
- never merges, never pushes `main`; tells the user to open a pull request;
- requires a commit message (no silent default);
- logs to screen and `logs/git-commit-push.txt`, ends with `RESULT: PASS|FAIL`, exits non-zero on any failure.

Steering Part 4 and the README were updated to describe the new behaviour, stage
named paths instead of `git add -A`, and integrate through a pull request.

## Variant search

Searched the whole repo (`git grep`) for `--no-verify`, `push origin main`,
`git-commit-push`, `ALLOW_MAIN_COMMIT` and `git add -A`.

| Location | Finding | Action |
|---|---|---|
| `scripts/git-commit-push.sh` | Reported instance | Fixed |
| `.kiro/steering/git-and-focus-discipline.md` Part 4 | Described the script as "commit, merge to main, push"; step 2 used `git add -A` | Fixed |
| `README.md` (2 places) | Same description | Fixed |
| `.claude/CLAUDE.md` | Generated copy of the steering | Regenerated (separate commit; see KRL-76) |
| `.kiro/steering/versioning.md` step 8, `docs/runbooks/release-process.md` step 7 | Release pushes `main` directly (`git push origin main --tags`) | **Not changed here.** No hook bypass, but it is a direct push to `main`. Release flow is redesigned in EXP-055 "Deploy deliberately" (KRL-57 / KRL-73). Flagged to the operator. |
| `git-and-focus-discipline.md` Part 3 checkpoint `git add -A && git commit -m "checkpoint: ..."` | Sweeping stage, but deliberately labeled checkpoint commits | Kept; revisit in the P2c consolidation (KRL-66) |
| Security hooks matching `git-commit-push.sh` | Still match the script name | No change needed |
| `install.sh`, `install.ps1` | Copy the script; no bypass of their own | No change needed |

Found 3 additional in-scope instances (steering, README x2) plus 1 out-of-scope
variant (release push to `main`), tracked separately.

## Impact

Every project that installed Kiro Rails and followed steering could have committed
unrelated or private files, skipped its security pre-commit checks, and pushed
unreviewed work straight to `main`.

## Regression Tests

`tests/unit/test_git_commit_push.sh`, run against throwaway git repos with an
isolated git config:

| Test | Type | Status |
|------|------|--------|
| BUG-001: pre-commit hook runs (no --no-verify) | Negative | Pass |
| BUG-001: never merges into local main | Negative | Pass |
| BUG-001: never pushes main to the remote | Negative | Pass |
| BUG-001: untracked unrelated files are not committed | Negative | Pass |
| BUG-001: refuses to commit on main | Negative | Pass |
| BUG-001: commits staged change on the feature branch | Positive | Pass |
| BUG-001: --push pushes only the feature branch, pre-push hook runs | Positive | Pass |
| BUG-001: nothing staged -> non-zero exit and RESULT: FAIL | Error path | Pass |
| BUG-001: a failing pre-commit hook blocks the commit | Error path | Pass |
| BUG-001: missing commit message -> refuses | Error path | Pass |

RED: 10/10 failed on the old script (`logs/test_git_commit_push-red.log`).
GREEN: 10/10 passed on the fixed script (`logs/test_git_commit_push-green.log`); shellcheck clean.
