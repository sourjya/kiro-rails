#!/usr/bin/env bash
# test_push_cadence_guard.sh - tests for scripts/push-cadence-guard.sh and the git
# pre-push template scripts/git-hooks/pre-push (task 77, EXP-055B section 2).
#
# Why this exists: agents kept pushing docs-only commits by themselves to branches
# that already had an open pull request, so each one re-ran the whole hosted CI. The
# rule: a docs-only push to a branch that already exists on the remote waits and
# rides along with the next code push, unless a named ticket is blocked on it. These
# tests pin which paths count as docs, the exceptions, and the real pre-push path.
#
# How it works: each test builds a throwaway bare "remote" and a clone, with git
# isolated from the operator's global config. The guard is fed the same stdin lines
# git gives a pre-push hook; one end-to-end test runs a real `git push` with the
# template installed. No network.
#
# Usage: bash tests/unit/test_push_cadence_guard.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="$ROOT/scripts/push-cadence-guard.sh"
HOOK_TEMPLATE="$ROOT/scripts/git-hooks/pre-push"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-pushcad.XXXXXX")"
PASSED=0
FAILED=0
ZERO=0000000000000000000000000000000000000000

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

# Isolate git from the operator's config (hooks, signing, templates).
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --file "$GIT_CONFIG_GLOBAL" user.email t@example.invalid
git config --file "$GIT_CONFIG_GLOBAL" user.name tester
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main

check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       output: ${OUT:-}" | head -4; fi
}
contains() { printf '%s' "$1" | grep -qE -- "$2"; }

# repo NAME: bare remote + clone with one code commit on branch feat/x pushed.
# Prints the clone path. REMOTE_SHA is the pushed tip.
repo() {
  local d="$WORK/$1"
  git init -q --bare "$d/remote.git"
  git clone -q "$d/remote.git" "$d/clone" 2>/dev/null
  ( cd "$d/clone" && mkdir -p src docs && echo 'print(1)' >src/app.py && echo '# r' >README.md \
    && git add . && git commit -qm init && git push -q origin main 2>/dev/null \
    && git checkout -qb feat/x && echo 'print(2)' >src/app.py && git commit -qam code \
    && git push -q origin feat/x 2>/dev/null )
  echo "$d/clone"
}
# commit_files CLONE MSG PATH...: writes each path and commits.
commit_files() {
  local c="$1" m="$2"; shift 2
  ( cd "$c" && for p in "$@"; do mkdir -p "$(dirname "$p")"; echo "x $RANDOM" >>"$p"; done && git add -- "$@" && git commit -qm "$m" )
}
# feed CLONE [LOCAL_REF REMOTE_REF REMOTE_SHA]: runs the guard as git's pre-push would.
feed() {
  local c="$1" lref="${2:-refs/heads/feat/x}" rref="${3:-refs/heads/feat/x}" rsha lsha
  lsha="$(cd "$c" && git rev-parse HEAD)"
  rsha="${4:-$(cd "$c" && git rev-parse "origin/${rref#refs/heads/}" 2>/dev/null || echo $ZERO)}"
  OUT="$(cd "$c" && printf '%s %s %s %s\n' "$lref" "$lsha" "$rref" "$rsha" | "$GUARD" origin "$c/../remote.git" 2>&1)"; RC=$?
}

# ──────────────────────────────────────────────
# Docs-only on an existing remote branch
# ──────────────────────────────────────────────
C=$(repo d1); commit_files "$C" "docs: a" docs/guide.md; feed "$C"
check "docs-only range on an existing remote branch -> refused (exit 1)" bash -c '[ "$1" -eq 1 ]' _ "$RC"
check "refusal says what to do next" contains "$OUT" "ride along|next code push"
C=$(repo d2); commit_files "$C" "docs: b" README.md docs/a/b.md; feed "$C"
check "README.md and docs/ files only -> refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
C=$(repo d3); commit_files "$C" "docs: c" src/notes.md; feed "$C"
check "markdown outside docs/ (not a rule file) -> docs, refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"

# ──────────────────────────────────────────────
# Allowed pushes
# ──────────────────────────────────────────────
C=$(repo a1); commit_files "$C" "docs" docs/g.md; commit_files "$C" "code" src/app.py; feed "$C"
check "mixed docs + code range -> allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a2); ( cd "$C" && git checkout -qb feat/new ); commit_files "$C" "docs" docs/g.md
feed "$C" refs/heads/feat/new refs/heads/feat/new "$ZERO"
check "docs-only push that creates a new remote branch -> allowed (one run)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a3); commit_files "$C" "data" data/table.csv; feed "$C"
check "unknown path type -> not docs, allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a3b); commit_files "$C" "deps" requirements.txt; feed "$C"
check "requirements.txt (dependency list, not docs) -> allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a3c); commit_files "$C" "fixture" tests/fixtures/sample.md; feed "$C"
check "markdown under tests/ (test input) -> not docs, allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a4); commit_files "$C" "rules" .kiro/steering/x.md; feed "$C"
check "steering markdown -> rule file, not docs, allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a5); commit_files "$C" "rules" CLAUDE.md; feed "$C"
check "CLAUDE.md -> rule file, allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a6); commit_files "$C" "rules" AGENTS.md .claude/skills/s/SKILL.md; feed "$C"
check "AGENTS.md and .claude/ skills -> rule files, allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a7); OUT="$(cd "$C" && printf '%s %s %s %s\n' "(delete)" "$ZERO" refs/heads/feat/x "$(git rev-parse HEAD)" | "$GUARD" origin x 2>&1)"; RC=$?
check "branch deletion line -> not this guard's business, allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
C=$(repo a8); commit_files "$C" "docs" docs/g.md; feed "$C" refs/heads/feat/x refs/heads/feat/x 1111111111111111111111111111111111111111
check "remote tip unknown locally -> cannot tell, allowed with a warning" bash -c '[ "$1" -eq 0 ] && printf "%s" "$2" | grep -qi "cannot tell"' _ "$RC" "$OUT"

# ──────────────────────────────────────────────
# Exceptions: blocked consumer and operator override
# ──────────────────────────────────────────────
C=$(repo e1); ( cd "$C" && mkdir -p docs && echo x >docs/c.md && git add docs/c.md && git commit -qm "docs: contract" -m "Unblocks: TASK-12" ); feed "$C"
check "docs-only with an Unblocks: trailer -> allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"
check "the blocked ticket is named in the output" contains "$OUT" "TASK-12"
C=$(repo e2); ( cd "$C" && mkdir -p docs && echo x >docs/c.md && git add docs/c.md && git commit -qm "docs" -m "Unblocks: " ); feed "$C"
check "empty Unblocks: trailer -> still refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"
C=$(repo e3); commit_files "$C" "docs" docs/g.md; OUT="$(cd "$C" && printf 'refs/heads/feat/x %s refs/heads/feat/x %s\n' "$(git rev-parse HEAD)" "$(git rev-parse origin/feat/x)" | KR_ALLOW_DOCS_PUSH=1 "$GUARD" origin x 2>&1)"; RC=$?
check "operator override KR_ALLOW_DOCS_PUSH=1 -> allowed with a warning" bash -c '[ "$1" -eq 0 ] && printf "%s" "$2" | grep -qi override' _ "$RC" "$OUT"
C=$(repo e4); commit_files "$C" "docs" docs/g.md; OUT="$(cd "$C" && printf 'refs/heads/feat/x %s refs/heads/feat/x %s\n' "$(git rev-parse HEAD)" "$(git rev-parse origin/feat/x)" | KR_ALLOW_DOCS_PUSH=yes "$GUARD" origin x 2>&1)"; RC=$?
check "override accepts exactly 1 only" bash -c '[ "$1" -eq 1 ]' _ "$RC"

# ──────────────────────────────────────────────
# Several refs in one push
# ──────────────────────────────────────────────
C=$(repo m1); commit_files "$C" "docs" docs/g.md
OUT="$(cd "$C" && { printf 'refs/heads/feat/x %s refs/heads/feat/x %s\n' "$(git rev-parse HEAD)" "$(git rev-parse origin/feat/x)"; printf 'refs/heads/other %s refs/heads/other %s\n' "$(git rev-parse HEAD)" "$ZERO"; } | "$GUARD" origin x 2>&1)"; RC=$?
check "one docs-only ref among several -> whole push refused" bash -c '[ "$1" -eq 1 ]' _ "$RC"

# ──────────────────────────────────────────────
# End to end: real git push through the template hook
# ──────────────────────────────────────────────
C=$(repo t1); mkdir -p "$C/scripts/git-hooks"; cp "$GUARD" "$C/scripts/"; cp "$HOOK_TEMPLATE" "$C/scripts/git-hooks/pre-push"
cp "$HOOK_TEMPLATE" "$C/.git/hooks/pre-push"; chmod +x "$C/.git/hooks/pre-push" "$C/scripts/push-cadence-guard.sh"
commit_files "$C" "docs" docs/g.md
BEFORE="$(git --git-dir="$WORK/t1/remote.git" rev-parse feat/x)"
OUT="$(cd "$C" && git push origin feat/x 2>&1)"; RC=$?
AFTER="$(git --git-dir="$WORK/t1/remote.git" rev-parse feat/x)"
check "real push: docs-only push refused by the pre-push hook" bash -c '[ "$1" -ne 0 ] && [ "$2" = "$3" ]' _ "$RC" "$BEFORE" "$AFTER"
commit_files "$C" "code" src/app.py
OUT="$(cd "$C" && git push origin feat/x 2>&1)"; RC=$?
check "real push: the next code push carries the docs commit" bash -c '[ "$1" -eq 0 ] && [ "$(git --git-dir="$2" rev-parse feat/x)" = "$(cd "$3" && git rev-parse HEAD)" ]' _ "$RC" "$WORK/t1/remote.git" "$C"

# ──────────────────────────────────────────────
# Usage
# ──────────────────────────────────────────────
OUT="$(printf 'garbage\n' | "$GUARD" origin x 2>&1)"; RC=$?
check "malformed stdin line -> exit 2, not a silent pass" bash -c '[ "$1" -eq 2 ]' _ "$RC"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
