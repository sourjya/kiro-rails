#!/usr/bin/env bash
# test_fix_spiral_hook.sh - BUG-002 variant: the fix-spiral-detector hook must not
# append a new chokepoint entry on every prompt.
#
# Why: the hook runs on every user prompt. While 3 of the last 5 commits are
# `fix` commits it appended a fresh "### CP-NNN: Fix spiral detected" entry to
# docs/engineering/chokepoint-log.md each time, so the log filled with numbered
# duplicates that were then swept into commits (same defect class as the
# changelog-maintenance hook, BUG-002 / task 76).
#
# The test runs the hook's real command (read from .kiro/hooks/
# fix-spiral-detector.json with jq) inside a throwaway git repo.
# Usage: bash tests/unit/test_fix_spiral_hook.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOOK="$ROOT/.kiro/hooks/fix-spiral-detector.json"   # Kiro V3 hook source since BUG-004
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-fix-spiral.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

CMD="$(jq -r '.hooks[0].action.command' "$HOOK")"

# repo_with_fixes NAME N - throwaway repo on branch fix/x with N fix commits on top
# of one base commit, and an empty chokepoint log. Sets REPO and LOG.
repo_with_fixes() {
  REPO="$WORK/$1"; LOG="$REPO/docs/engineering/chokepoint-log.md"
  mkdir -p "$REPO/docs/engineering"
  export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
  printf '[user]\n\tname = Test\n\temail = test@example.invalid\n[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
  git -C "$REPO" init -q
  printf '# Chokepoint Log\n' > "$LOG"
  git -C "$REPO" add -A && git -C "$REPO" commit -q -m "docs: base"
  git -C "$REPO" checkout -q -b fix/x
  local i
  for i in $(seq 1 "$2"); do
    echo "$i" > "$REPO/f.txt"; git -C "$REPO" add f.txt; git -C "$REPO" commit -q -m "fix: attempt $i"
  done
}

run_hook() { (cd "$REPO" && bash -c "$CMD" 2>&1); }

echo "test_fix_spiral_hook.sh - hook: $HOOK"

repo_with_fixes spiral 3
run_hook > /dev/null
OUT2="$(run_hook)"
N="$(grep -c 'Fix spiral detected on' "$LOG")"
if [ "$N" = "1" ]; then r=0; else r=1; fi
check "BUG-002 variant: two prompts during one spiral log one entry" "$r" "entries=$N"

if printf '%s' "$OUT2" | grep -q 'FIX SPIRAL DETECTED'; then r=0; else r=1; fi
check "the warning is still shown on every prompt" "$r" "out: $OUT2"

if [ "$(run_hook >/dev/null; grep -c '^### CP-' "$LOG")" = "1" ]; then r=0; else r=1; fi
check "a third prompt still adds nothing" "$r" "CP entries: $(grep -c '^### CP-' "$LOG")"

repo_with_fixes calm 2
OUT="$(run_hook)"
if [ "$OUT" = "OK" ] && [ "$(grep -c '^### CP-' "$LOG")" = "0" ]; then r=0; else r=1; fi
check "fewer than 3 fix commits -> OK and no entry" "$r" "out=$OUT"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
