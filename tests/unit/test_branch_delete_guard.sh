#!/usr/bin/env bash
# test_branch_delete_guard.sh - tests for scripts/branch-delete-guard.sh (task 82,
# EXP-055B section 3).
#
# Why this exists: on 2026-12-12 a stacked pull request closed, unmerged, two seconds
# after the branch it targeted was merged and deleted. The guard refuses to delete a
# remote branch while any open pull request targets it. These tests pin every
# deletion form the guard must catch, the forms it must leave alone, the hook input
# from both agents, and fail-closed behaviour when GitHub cannot be asked.
#
# How it works: a fake `gh` on PATH answers from JSON files in $FAKE_GH_DIR
# (open PRs per base branch, PR heads, the default branch). Nothing reaches GitHub.
#
# Usage: bash tests/unit/test_branch_delete_guard.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="$ROOT/scripts/branch-delete-guard.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-bdguard.XXXXXX")"
PASSED=0
FAILED=0

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

# ──────────────────────────────────────────────
# Fake gh
# ──────────────────────────────────────────────
# Serves:  gh pr list --state open --base B ...   -> $FAKE_GH_DIR/base/<B>.json or []
#          gh pr list --state all --head B ...    -> $FAKE_GH_DIR/head/<B>.json or []
#          gh pr view N ...                       -> $FAKE_GH_DIR/pr/<N>.json
#          gh repo view ...                       -> {"defaultBranchRef":{"name":"main"}}
# FAKE_GH_FAIL=1 makes every call fail. Every call is logged to $FAKE_GH_DIR/calls.log.
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$FAKE_GH_DIR/calls.log"
[ "${FAKE_GH_FAIL:-0}" = 1 ] && { echo "HTTP 502" >&2; exit 1; }
key() { echo "$1" | tr '/' '_'; }
case "$1 $2" in
  "pr list")
    state="" base="" head=""
    while [ $# -gt 0 ]; do
      case "$1" in --state) state="$2"; shift ;; --base) base="$2"; shift ;; --head) head="$2"; shift ;; esac; shift
    done
    if [ -n "$base" ]; then f="$FAKE_GH_DIR/base/$(key "$base").json"; else f="$FAKE_GH_DIR/head/$(key "$head").json"; fi
    [ -f "$f" ] && cat "$f" || echo '[]' ;;
  "pr view")
    n="$3"; case "$n" in -*|"") n=current ;; esac
    f="$FAKE_GH_DIR/pr/$n.json"; [ -f "$f" ] && cat "$f" || { echo "no pull requests found" >&2; exit 1; } ;;
  "repo view") echo '{"defaultBranchRef":{"name":"main"}}' ;;
  *) echo "fake gh: unhandled: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$WORK/bin/gh"

# fixtures NAME: a fresh fake-gh data dir with one parent branch feat/a that has an
# open child PR #31, a branch feat/b with child #40, and feat/lone with none.
fixtures() {
  local d="$WORK/$1"
  mkdir -p "$d/base" "$d/head" "$d/pr"; : >"$d/calls.log"
  echo '[{"number":31,"title":"child of a","headRefName":"feat/a-child","url":"https://example.invalid/pull/31"}]' >"$d/base/feat_a.json"
  echo '[{"number":40,"title":"child of b","headRefName":"feat/b-child","url":"https://example.invalid/pull/40"}]' >"$d/base/feat_b.json"
  echo '[{"number":29,"baseRefName":"main","state":"OPEN"}]' >"$d/head/feat_a.json"
  echo '{"number":29,"headRefName":"feat/a","baseRefName":"main"}' >"$d/pr/29.json"
  echo '{"number":50,"headRefName":"feat/lone","baseRefName":"main"}' >"$d/pr/50.json"
  echo '{"number":29,"headRefName":"feat/a","baseRefName":"main"}' >"$d/pr/current.json"
  echo "$d"
}

check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       output: ${OUT:-}" | head -4; fi
}
contains() { printf '%s' "$1" | grep -qE -- "$2"; }
# g DIR ARGS...: run the guard with the fake gh; sets OUT (stdout+stderr) and RC.
g() { local d="$1"; shift; OUT="$(PATH="$WORK/bin:$PATH" FAKE_GH_DIR="$d" "$GUARD" "$@" 2>&1)"; RC=$?; }
calls() { wc -l <"$1/calls.log" | tr -d ' '; }

# ──────────────────────────────────────────────
# --branch
# ──────────────────────────────────────────────
D=$(fixtures br1); g "$D" --branch feat/a
check "branch with an open child PR -> refused (exit 1)" bash -c '[ "$1" -eq 1 ]' _ "$RC"
check "refusal names the child PR" contains "$OUT" "#31"
check "refusal gives the retarget command onto the parent's base" contains "$OUT" "gh pr edit 31 --base main"
D=$(fixtures br2); g "$D" --branch feat/lone
check "branch without dependents -> allowed (exit 0)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
D=$(fixtures br3); g "$D" --branch main
check "default branch -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures br4); FAKE_GH_FAIL=1 g "$D" --branch feat/lone
check "GitHub unreachable -> cannot verify, exit 2 (fail closed)" bash -c '[ "$1" -eq 2 ]' _ "$RC"
check "cannot-verify message says why" contains "$OUT" "cannot verify"

# ──────────────────────────────────────────────
# --command: deletion forms that must be checked
# ──────────────────────────────────────────────
D=$(fixtures c1); g "$D" --command "git push origin --delete feat/a"
check "git push --delete -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c2); g "$D" --command "git push origin -d feat/a"
check "git push -d -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c3); g "$D" --command "git push origin :feat/a"
check "git push :branch (empty source refspec) -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c4); g "$D" --command "git push --delete origin feat/lone feat/b"
check "several branches: refused if any has a dependent" bash -c '[ "$1" -eq 1 ] && printf "%s" "$2" | grep -q "#40"' _ "$RC" "$OUT"
D=$(fixtures c5); g "$D" --command "gh pr merge 29 --merge --delete-branch"
check "gh pr merge --delete-branch -> resolves the PR head, refused" bash -c '[ "$1" -eq 1 ] && printf "%s" "$2" | grep -q "feat/a"' _ "$RC" "$OUT"
D=$(fixtures c6); g "$D" --command "gh pr merge 29 -d --squash"
check "gh pr merge -d -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c7); g "$D" --command "gh pr merge --merge --delete-branch"
check "gh pr merge without a number uses the current PR" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c8); g "$D" --command "gh api -X DELETE repos/o/r/git/refs/heads/feat/a"
check "gh api DELETE on a branch ref -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c9); g "$D" --command "gh api --method DELETE repos/o/r/git/refs/heads/feat/b"
check "gh api --method DELETE -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c10); g "$D" --command "cd repo && git fetch && git push origin --delete feat/a"
check "deletion inside a chained command -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
D=$(fixtures c11); g "$D" --command "gh pr merge 50 --merge --delete-branch"
check "merge-and-delete of a branch with no dependents -> allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"

# ──────────────────────────────────────────────
# --command: forms that must be left alone (and must not call GitHub)
# ──────────────────────────────────────────────
D=$(fixtures n1); g "$D" --command "git push origin feat/a"
check "ordinary push -> allowed, no GitHub call" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 0 ]' _ "$RC" "$(calls "$D")"
D=$(fixtures n2); g "$D" --command "git branch -D feat/a"
check "local branch delete -> allowed (does not touch the remote PR base)" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 0 ]' _ "$RC" "$(calls "$D")"
D=$(fixtures n3); g "$D" --command "gh pr merge 29 --merge"
check "merge without delete -> allowed, no GitHub call" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 0 ]' _ "$RC" "$(calls "$D")"
D=$(fixtures n4); g "$D" --command "ls -la"
check "unrelated command -> allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"

# ──────────────────────────────────────────────
# --hook: event JSON from both agents
# ──────────────────────────────────────────────
hook() { local d="$1" json="$2"; OUT="$(printf '%s' "$json" | PATH="$WORK/bin:$PATH" FAKE_GH_DIR="$d" "$GUARD" --hook 2>&1)"; RC=$?; }
D=$(fixtures h1); hook "$D" '{"tool_name":"Bash","tool_input":{"command":"git push origin --delete feat/a"}}'
check "hook (Claude Code event): refused -> exit 2 so the call is blocked" bash -c '[ "$1" -eq 2 ] && printf "%s" "$2" | grep -q "#31"' _ "$RC" "$OUT"
D=$(fixtures h2); hook "$D" '{"hook_event_name":"PreToolUse","tool_name":"execute_bash","tool_input":{"command":"gh pr merge 29 -d"}}'
check "hook (Kiro event): refused -> exit 2" bash -c '[ "$1" -eq 2 ]' _ "$RC"
D=$(fixtures h3); hook "$D" '{"tool_input":{"command":"git status"}}'
check "hook: harmless command -> exit 0" bash -c '[ "$1" -eq 0 ]' _ "$RC"
D=$(fixtures h4); hook "$D" 'not json'
check "hook: unreadable event -> exit 0 (never breaks the turn)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
D=$(fixtures h5); FAKE_GH_FAIL=1 hook "$D" '{"tool_input":{"command":"git push origin --delete feat/lone"}}'
check "hook: deletion while GitHub unreachable -> blocked (exit 2)" bash -c '[ "$1" -eq 2 ]' _ "$RC"

# ──────────────────────────────────────────────
# Operator override
# ──────────────────────────────────────────────
D=$(fixtures o1); KR_ALLOW_BRANCH_DELETE=1 g "$D" --branch feat/a
check "override set by the operator -> allowed with a warning" bash -c '[ "$1" -eq 0 ] && printf "%s" "$2" | grep -qi "override"' _ "$RC" "$OUT"
D=$(fixtures o2); KR_ALLOW_BRANCH_DELETE=yes g "$D" --branch feat/a
check "override only accepts exactly 1" bash -c '[ "$1" -eq 1 ]' _ "$RC"

# ──────────────────────────────────────────────
# Usage
# ──────────────────────────────────────────────
D=$(fixtures u1); g "$D"
check "no arguments -> exit 3 usage" bash -c '[ "$1" -eq 3 ]' _ "$RC"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
