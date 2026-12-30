#!/usr/bin/env bash
# git-commit-push.sh - commit already-staged changes on a feature branch, optionally
# push that branch. Never touches main. Never skips git hooks.
#
# Role: the standard commit helper that steering (git-and-focus-discipline.md,
# Part 4) points agents at, so every commit is captured to a log file.
#
# Why it looks like this (BUG-001 / task 58): the previous version ran `git add -A`,
# `git commit --no-verify`, merged the branch into main locally and ran
# `git push origin main --no-verify`. That skipped every commit and push hook and
# bypassed pull requests and CI for every project that installed Kiro Rails.
# Integration into main now happens only through a pull request.
#
# Usage:
#   git add <the files for this one logical change>
#   bash scripts/git-commit-push.sh "feat: description"          # commit only
#   bash scripts/git-commit-push.sh --push "feat: description"   # commit, then push this branch
#
# Behaviour:
#   - Commits only what is already staged; it never stages files itself, so stray
#     or unrelated files cannot ride along.
#   - Refuses to run on main, master or a detached HEAD.
#   - Git hooks (pre-commit, commit-msg, pre-push) always run.
#   - --push pushes the current branch to origin (sets upstream). Open the PR yourself
#     (for example `gh pr create`); this script never merges.
#
# Output: screen and logs/git-commit-push.txt (overwritten each run). Last line is
# "RESULT: PASS" or "RESULT: FAIL". Exit code 0 on success, 1 on any failure.
set -uo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
LOG_DIR="$REPO/logs"
OUT="$LOG_DIR/git-commit-push.txt"
# Branches this script must never commit to or push; integration goes through a PR.
PROTECTED_BRANCHES_RE='^(main|master)$'

mkdir -p "$LOG_DIR"
: > "$OUT"

# log MESSAGE - print to screen and append to the log file.
log() { printf '%s\n' "$*" | tee -a "$OUT"; }

# fail MESSAGE - report the reason, end with RESULT: FAIL, exit 1.
fail() { log "ERROR: $*"; log "RESULT: FAIL"; exit 1; }

# run CMD... - show the command, run it, capture its output in the log, return its exit code.
run() {
  log "\$ $*"
  "$@" 2>&1 | tee -a "$OUT"
  local rc=${PIPESTATUS[0]}
  log "exit: $rc"
  return "$rc"
}

# ──────────────────────────────────────────────
# Arguments
# ──────────────────────────────────────────────
PUSH=0
if [ "${1:-}" = "--push" ]; then PUSH=1; shift; fi
MSG="${1:-}"
[ -n "$MSG" ] || fail "commit message required. Usage: $0 [--push] \"type: description\""

cd "$REPO" || fail "cannot cd to $REPO"

# ──────────────────────────────────────────────
# Preconditions
# ──────────────────────────────────────────────
BRANCH="$(git branch --show-current)"
[ -n "$BRANCH" ] || fail "detached HEAD; check out a feature branch first"
if printf '%s' "$BRANCH" | grep -qE "$PROTECTED_BRANCHES_RE"; then
  fail "on protected branch '$BRANCH'; create a feature branch (git checkout -b feat/...) and commit there"
fi
if git diff --cached --quiet; then
  fail "nothing staged; stage the files for this change with 'git add <paths>' first"
fi

log "=== COMMIT on $BRANCH ==="
run git diff --cached --stat
run git commit -m "$MSG" || fail "git commit failed (a hook may have rejected it; see output above)"

if [ "$PUSH" -eq 1 ]; then
  log "=== PUSH $BRANCH ==="
  run git push -u origin "$BRANCH" || fail "git push failed (a pre-push hook may have rejected it; see output above)"
  log "Next: open a pull request for $BRANCH (for example: gh pr create). Do not merge locally."
fi

log "=== LAST COMMITS ==="
run git log --oneline -3
log "RESULT: PASS"
