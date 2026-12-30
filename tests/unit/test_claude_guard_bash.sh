#!/usr/bin/env bash
# test_claude_guard_bash.sh - tests for scripts/claude-guard-bash.sh (task 87).
#
# Why this exists: the guard blocks git operations that reach outside the project root.
# It ran `printf "$CLEAN" | grep -qE ...` under `set -o pipefail`. When the command text
# is larger than the pipe buffer (about 64 KB) and the match comes early, `grep -q`
# exits at the match while printf is still writing; printf gets SIGPIPE, pipefail makes
# the test false, and the guard let the command through (fail open). Found as a variant
# of chokepoint CP-003. These tests pin blocking for small and large commands.
#
# How it works: a throwaway git repo is the project root; the hook event JSON is built
# with jq and piped in, as Claude Code does. No real git operation runs.
#
# Usage: bash tests/unit/test_claude_guard_bash.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="$ROOT/scripts/claude-guard-bash.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-guardbash.XXXXXX")"
PASSED=0
FAILED=0

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git init -q "$WORK/proj"

check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       rc=${RC:-}" ; fi
}
# run CMD: feed CMD to the guard as a Claude Code hook event; sets RC.
run() {
  # Build the JSON from a file, not `--arg`: a 200 KB argument exceeds the argument-size
  # limit ("Argument list too long") and would leave the event empty.
  printf '%s' "$1" >"$WORK/cmd.txt"
  jq -Rs '{tool_name:"Bash",tool_input:{command:.}}' <"$WORK/cmd.txt" >"$WORK/event.json"
  [ -s "$WORK/event.json" ] || { echo "test harness: empty event" >&2; RC=99; return; }
  ( cd "$WORK/proj" && bash "$GUARD" <"$WORK/event.json" >/dev/null 2>&1 ); RC=$?
}
# About 400 KB of harmless MULTI-LINE text after the match. It must be many lines: grep
# reads a whole line before matching, so one long line never leaves unread input behind,
# and the failure (grep -q exiting while printf still writes) never shows.
FILL="$(for i in $(seq 1 40000); do printf 'echo line%s\n' "$i"; done)"

run "git -C /elsewhere/repo status"
check "small: git -C outside the root -> blocked (exit 2)" bash -c '[ "$1" -eq 2 ]' _ "$RC"
run "git -C /elsewhere/repo status; echo $FILL"
check "large: git -C outside the root, then ~400 KB of more lines -> still blocked" bash -c '[ "$1" -eq 2 ]' _ "$RC"
run "git reset --hard /elsewhere/repo; echo $FILL"
check "large: destructive git on an outside path, then ~400 KB of more lines -> still blocked" bash -c '[ "$1" -eq 2 ]' _ "$RC"
run "echo $FILL"
check "large harmless command -> allowed (exit 0)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
run "git status"
check "small harmless git -> allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
