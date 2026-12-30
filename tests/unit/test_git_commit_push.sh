#!/usr/bin/env bash
# test_git_commit_push.sh - regression tests for scripts/git-commit-push.sh (BUG-001, task 58).
#
# Why this exists: the script that steering tells every agent to use for commits
# used to run `git add -A`, `git commit --no-verify`, merge into main locally and
# `git push origin main --no-verify`. That skipped every commit and push hook and
# bypassed the PR/CI path. These tests pin the safe behaviour:
#   - git hooks always run (no --no-verify),
#   - only already-staged changes are committed (no sweeping `git add -A`),
#   - the script refuses to run on main/master or a detached HEAD,
#   - it never merges into main and never pushes main,
#   - `--push` pushes only the current feature branch, with the pre-push hook running,
#   - every failure exits non-zero and ends with "RESULT: FAIL".
#
# How it works: each test builds a throwaway bare "remote" and a clone of it in a
# temp dir, installs marker-writing git hooks, copies the script under test into
# the clone, and inspects the resulting git state. Git is isolated from the
# operator's global config (GIT_CONFIG_GLOBAL) so global hooks or signing
# settings cannot change the result. No network, no real remotes.
#
# Usage: bash tests/unit/test_git_commit_push.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT_UNDER_TEST="$ROOT/scripts/git-commit-push.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK_ROOT="$(mktemp -d "$TMP_BASE/test-git-commit-push.XXXXXX")"

PASSED=0
FAILED=0

# Remove only the temp tree this run created, on any exit.
cleanup() { [ -n "$WORK_ROOT" ] && [ -d "$WORK_ROOT" ] && rm -rf -- "$WORK_ROOT"; }
trap cleanup EXIT

# ──────────────────────────────────────────────
# Fixture helpers
# ──────────────────────────────────────────────

# new_fixture NAME - create a bare remote and a clone with one commit on main.
# Sets globals: REMOTE, CLONE, HOOK_LOG. Installs pre-commit and pre-push hooks
# that append their name to HOOK_LOG, so a test can prove the hook ran.
new_fixture() {
  local dir="$WORK_ROOT/$1"
  mkdir -p "$dir"
  REMOTE="$dir/remote.git"
  CLONE="$dir/clone"
  HOOK_LOG="$dir/hooks.log"
  : > "$HOOK_LOG"

  # Isolated global config: identity only, no hooksPath, no signing.
  export GIT_CONFIG_GLOBAL="$dir/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  printf '[user]\n\tname = Test\n\temail = test@example.invalid\n[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"

  git init -q --bare "$REMOTE"
  git clone -q "$REMOTE" "$CLONE" 2>/dev/null
  mkdir -p "$CLONE/scripts" "$CLONE/.githooks"
  cp "$SCRIPT_UNDER_TEST" "$CLONE/scripts/git-commit-push.sh"

  for hook in pre-commit pre-push; do
    printf '#!/usr/bin/env bash\necho %s >> "%s"\nexit 0\n' "$hook" "$HOOK_LOG" > "$CLONE/.githooks/$hook"
    chmod +x "$CLONE/.githooks/$hook"
  done
  git -C "$CLONE" config core.hooksPath .githooks

  echo "base" > "$CLONE/app.txt"
  # Mirror the real repo: the script writes logs/ inside the repo, and kiro-rails
  # ignores logs/ (.gitignore). Without this the old script's own log file blocks
  # its `git checkout main`, hiding the merge-to-main behaviour under test.
  printf 'logs/\n' > "$CLONE/.gitignore"
  git -C "$CLONE" add app.txt scripts .githooks .gitignore
  git -C "$CLONE" commit -q -m "init" --no-verify   # fixture setup only, not the code under test
  git -C "$CLONE" push -q origin main 2>/dev/null
  : > "$HOOK_LOG"
}

# run_script ARGS... - run the copied script inside the clone; sets RC and OUTPUT.
run_script() {
  OUTPUT="$(cd "$CLONE" && bash scripts/git-commit-push.sh "$@" 2>&1)"
  RC=$?
}

# check NAME CONDITION_RESULT DETAIL - record one assertion.
check() {
  local name="$1" ok="$2" detail="$3"
  if [ "$ok" = "0" ]; then
    PASSED=$((PASSED + 1)); echo "  PASS  $name"
  else
    FAILED=$((FAILED + 1)); echo "  FAIL  $name -- $detail"
  fi
}

# ──────────────────────────────────────────────
# Negative tests (reproduce BUG-001; fail on the unfixed script)
# ──────────────────────────────────────────────

test_bug001_commit_hook_runs() {
  new_fixture hook-runs
  git -C "$CLONE" checkout -q -b feat/x
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script "feat: change"
  grep -q '^pre-commit$' "$HOOK_LOG"
  check "BUG-001: pre-commit hook runs (no --no-verify)" $? "hook log: $(tr '\n' ' ' < "$HOOK_LOG")"
}

test_bug001_local_main_untouched() {
  new_fixture local-main
  local before; before="$(git -C "$CLONE" rev-parse main)"
  git -C "$CLONE" checkout -q -b feat/x
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script "feat: change"
  [ "$(git -C "$CLONE" rev-parse main)" = "$before" ]
  check "BUG-001: never merges into local main" $? "main moved"
}

test_bug001_remote_main_untouched() {
  new_fixture remote-main
  local before; before="$(git -C "$REMOTE" rev-parse main)"
  git -C "$CLONE" checkout -q -b feat/x
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script --push "feat: change"
  [ "$(git -C "$REMOTE" rev-parse main)" = "$before" ]
  check "BUG-001: never pushes main to the remote" $? "remote main moved"
}

test_bug001_unstaged_files_not_swept() {
  new_fixture no-sweep
  git -C "$CLONE" checkout -q -b feat/x
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  echo "stray" > "$CLONE/unrelated.txt"
  run_script "feat: change"
  ! git -C "$CLONE" ls-files --error-unmatch unrelated.txt >/dev/null 2>&1
  check "BUG-001: untracked unrelated files are not committed" $? "unrelated.txt was committed"
}

test_bug001_refuses_on_main() {
  new_fixture on-main
  local before; before="$(git -C "$CLONE" rev-parse HEAD)"
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script "feat: change"
  [ "$RC" -ne 0 ] && [ "$(git -C "$CLONE" rev-parse HEAD)" = "$before" ]
  check "BUG-001: refuses to commit on main" $? "rc=$RC"
}

# ──────────────────────────────────────────────
# Positive and error-path tests (pass after the fix)
# ──────────────────────────────────────────────

test_bug001_commits_staged_on_feature_branch() {
  new_fixture positive-commit
  git -C "$CLONE" checkout -q -b feat/x
  local before; before="$(git -C "$CLONE" rev-parse HEAD)"
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script "feat: change"
  [ "$RC" -eq 0 ] \
    && [ "$(git -C "$CLONE" rev-parse HEAD^)" = "$before" ] \
    && [ "$(git -C "$CLONE" log -1 --format=%s)" = "feat: change" ] \
    && [ "$(git -C "$CLONE" branch --show-current)" = "feat/x" ] \
    && printf '%s' "$OUTPUT" | grep -q 'RESULT: PASS'
  check "BUG-001: commits staged change on the feature branch" $? "rc=$RC"
}

test_bug001_push_feature_branch_only() {
  new_fixture positive-push
  git -C "$CLONE" checkout -q -b feat/x
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script --push "feat: change"
  [ "$RC" -eq 0 ] \
    && [ "$(git -C "$REMOTE" rev-parse feat/x 2>/dev/null)" = "$(git -C "$CLONE" rev-parse HEAD)" ] \
    && grep -q '^pre-push$' "$HOOK_LOG"
  check "BUG-001: --push pushes only the feature branch, pre-push hook runs" $? "rc=$RC hooks: $(tr '\n' ' ' < "$HOOK_LOG")"
}

test_bug001_nothing_staged_fails() {
  new_fixture nothing-staged
  git -C "$CLONE" checkout -q -b feat/x
  echo "unstaged" >> "$CLONE/app.txt"
  run_script "feat: change"
  [ "$RC" -ne 0 ] && printf '%s' "$OUTPUT" | grep -q 'RESULT: FAIL'
  check "BUG-001: nothing staged -> non-zero exit and RESULT: FAIL" $? "rc=$RC"
}

test_bug001_failing_hook_blocks_commit() {
  new_fixture failing-hook
  printf '#!/usr/bin/env bash\nexit 1\n' > "$CLONE/.githooks/pre-commit"
  git -C "$CLONE" checkout -q -b feat/x
  local before; before="$(git -C "$CLONE" rev-parse HEAD)"
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  run_script "feat: change"
  [ "$RC" -ne 0 ] && [ "$(git -C "$CLONE" rev-parse HEAD)" = "$before" ] \
    && printf '%s' "$OUTPUT" | grep -q 'RESULT: FAIL'
  check "BUG-001: a failing pre-commit hook blocks the commit" $? "rc=$RC"
}

test_bug001_missing_message_fails() {
  new_fixture no-message
  git -C "$CLONE" checkout -q -b feat/x
  echo "change" >> "$CLONE/app.txt"; git -C "$CLONE" add app.txt
  local before; before="$(git -C "$CLONE" rev-parse HEAD)"
  run_script
  [ "$RC" -ne 0 ] && [ "$(git -C "$CLONE" rev-parse HEAD)" = "$before" ]
  check "BUG-001: missing commit message -> refuses (no default message)" $? "rc=$RC"
}

echo "test_git_commit_push.sh - script: $SCRIPT_UNDER_TEST"
test_bug001_commit_hook_runs
test_bug001_local_main_untouched
test_bug001_remote_main_untouched
test_bug001_unstaged_files_not_swept
test_bug001_refuses_on_main
test_bug001_commits_staged_on_feature_branch
test_bug001_push_feature_branch_only
test_bug001_nothing_staged_fails
test_bug001_failing_hook_blocks_commit
test_bug001_missing_message_fails
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
