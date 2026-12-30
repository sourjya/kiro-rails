#!/usr/bin/env bash
# test_branch_check.sh - tests for scripts/branch-check.sh (task 72, EXP-055 section 3.2,
# EXP-055B section 3) and the shared PR lookup scripts/lib/pr-graph.sh.
#
# Why this exists: branch-check.sh is the detective control for branch sprawl. task 72
# adds two things it could not see: how stale each branch is (age, commits and days
# behind main, merged-but-alive), and the pull-request graph (a branch other PRs build
# on, a parent that merged or was squash-merged, a child PR that carries an open
# parent's commits). The first block pins today's behaviour so the extension cannot
# break it.
#
# How it works: throwaway git repos with commit dates set through GIT_*_DATE, git
# isolated from the operator's config, and a fake `gh` that serves recorded PR JSON
# from $FAKE_GH_DIR/all.json. Nothing reaches GitHub.
#
# Usage: bash tests/unit/test_branch_check.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BC="$ROOT/scripts/branch-check.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-branchcheck.XXXXXX")"
PASSED=0
FAILED=0

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --file "$GIT_CONFIG_GLOBAL" user.email t@example.invalid
git config --file "$GIT_CONFIG_GLOBAL" user.name tester
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main

# Fake gh: `gh pr list --state all ...` -> $FAKE_GH_DIR/all.json; FAKE_GH_FAIL=1 fails.
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$FAKE_GH_DIR/calls.log"
[ "${FAKE_GH_FAIL:-0}" = 1 ] && { echo "HTTP 502" >&2; exit 1; }
case "$1 $2" in
  "pr list") cat "$FAKE_GH_DIR/all.json" 2>/dev/null || echo '[]' ;;
  "repo view") echo '{"defaultBranchRef":{"name":"main"}}' ;;
  *) echo "fake gh: unhandled: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$WORK/bin/gh"

check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       output: ${OUT:-}" | head -6; fi
}
contains() { printf '%s' "$1" | grep -qE -- "$2"; }

# commit_at REPO DAYS_AGO FILE MSG: commit FILE with author and committer dates DAYS_AGO days back.
commit_at() {
  local r="$1" d="$2" f="$3" m="$4" when
  when="$(date -d "-$d days" '+%Y-%m-%dT%H:%M:%S')"
  ( cd "$r" && mkdir -p "$(dirname "$f")" && echo "$m $RANDOM" >>"$f" && git add -- "$f" \
    && GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" git commit -qm "$m" )
}
# newrepo NAME: repo with one main commit 30 days ago.
newrepo() { local r="$WORK/$1"; git init -q "$r"; commit_at "$r" 30 README.md init; echo "$r"; }
# bc REPO ARGS...: run branch-check in REPO with the fake gh; sets OUT and RC.
bc() { local r="$1"; shift; OUT="$(cd "$r" && PATH="$WORK/bin:$PATH" FAKE_GH_DIR="$r/.gh" "$BC" "$@" 2>&1)"; RC=$?; }
# ghdata REPO JSON: what the fake gh returns for this repo.
ghdata() { mkdir -p "$1/.gh"; printf '%s\n' "$2" >"$1/.gh/all.json"; : >"$1/.gh/calls.log"; }

# ──────────────────────────────────────────────
# Today's behaviour (characterization)
# ──────────────────────────────────────────────
R=$(newrepo c1); ( cd "$R" && git checkout -qb feat/auth ); commit_at "$R" 1 src/auth.py a; ( cd "$R" && git checkout -q main )
bc "$R" auth
check "area mode lists the unmerged branch touching the area" bash -c 'printf "%s" "$1" | grep -q "feat/auth" && printf "%s" "$1" | grep -q "src/auth.py"' _ "$OUT"
( cd "$R" && git checkout -qb feat/other ); commit_at "$R" 1 src/auth.py b
bc "$R"
check "no-arg mode reports another branch editing the same file" bash -c 'printf "%s" "$1" | grep -q "feat/auth" && printf "%s" "$1" | grep -q "overlaps"' _ "$OUT"

# ──────────────────────────────────────────────
# --status: staleness
# ──────────────────────────────────────────────
R=$(newrepo s1); ( cd "$R" && git checkout -qb feat/fresh ); commit_at "$R" 1 a.py x
( cd "$R" && git checkout -q main ); commit_at "$R" 0 m.py y; commit_at "$R" 0 m.py z
bc "$R" --status
check "status: shows commits behind main for each branch" contains "$OUT" "feat/fresh.*behind=2"
check "status: a fresh branch is OK, exit 0" bash -c '[ "$1" -eq 0 ] && printf "%s" "$2" | grep -E "feat/fresh.*OK" >/dev/null' _ "$RC" "$OUT"

R=$(newrepo s2); ( cd "$R" && git checkout -qb feat/many ); commit_at "$R" 1 a.py x; ( cd "$R" && git checkout -q main )
for i in $(seq 1 51); do commit_at "$R" 0 "m$((i % 3)).py" "c$i"; done
bc "$R" --status
check "status: 51 commits behind -> WARN" contains "$OUT" "feat/many.*WARN"

# "Days behind" = days since the oldest main commit the branch does not have.
R=$(newrepo s3); commit_at "$R" 6 base.py b; ( cd "$R" && git checkout -qb feat/old ); commit_at "$R" 6 a.py x
( cd "$R" && git checkout -q main ); commit_at "$R" 5 m.py y
bc "$R" --status
check "status: missing main commits for 5 days -> WARN (default 3 days)" contains "$OUT" "feat/old.*WARN"

R=$(newrepo s4); commit_at "$R" 10 base.py b; ( cd "$R" && git checkout -qb feat/stale ); commit_at "$R" 10 a.py x
( cd "$R" && git checkout -q main ); commit_at "$R" 9 m.py y
bc "$R" --status
check "status: 9 days behind -> BLOCK, exit 1" bash -c '[ "$1" -eq 1 ] && printf "%s" "$2" | grep -E "feat/stale.*BLOCK" >/dev/null' _ "$RC" "$OUT"
bc "$R" --can-branch-from feat/stale
check "can-branch-from a blocked stream -> exit 1 with the sync step" bash -c '[ "$1" -eq 1 ] && printf "%s" "$2" | grep -q "git merge main"' _ "$RC" "$OUT"
OUT="$(cd "$R" && KR_BLOCK_BEHIND_DAYS=30 "$BC" --can-branch-from feat/stale 2>&1)"; RC=$?
check "thresholds are overridable (KR_BLOCK_BEHIND_DAYS)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
bc "$R" --can-branch-from main
check "can-branch-from main -> always allowed" bash -c '[ "$1" -eq 0 ]' _ "$RC"

R=$(newrepo s5); ( cd "$R" && git checkout -qb feat/done ); commit_at "$R" 2 a.py x
( cd "$R" && git checkout -q main && git merge -q --no-ff feat/done -m merge )
bc "$R" --status
check "status: a branch fully merged into main but still present -> MERGED-ALIVE" contains "$OUT" "feat/done.*MERGED-ALIVE"
check "status: age shown in days" contains "$OUT" "age=[0-9]+d"

R=$(newrepo s6); ( cd "$R" && git checkout -qb feat/empty && git checkout -q main )
bc "$R" --status
check "status: a new branch with no commits yet -> NEW, not MERGED-ALIVE" bash -c 'printf "%s" "$1" | grep -E "feat/empty.*NEW" >/dev/null && ! printf "%s" "$1" | grep -E "feat/empty.*MERGED-ALIVE" >/dev/null' _ "$OUT"

# Same case on a long history (where an early-exit grep breaks the pipe under pipefail).
R=$(newrepo s7); for i in $(seq 1 3000); do echo "$i" >>"$R/big.txt"; done
( cd "$R" && git add big.txt && git commit -qm big && for i in $(seq 1 400); do git commit -q --allow-empty -m "e$i"; done \
  && git checkout -qb feat/empty-long && git checkout -q main )
bc "$R" --status
check "status: new branch on a long history -> NEW (no false MERGED-ALIVE)" bash -c 'printf "%s" "$1" | grep -E "feat/empty-long.*NEW" >/dev/null' _ "$OUT"

# ──────────────────────────────────────────────
# --prs: pull-request graph
# ──────────────────────────────────────────────
pr() { printf '{"number":%s,"state":"%s","headRefName":"%s","baseRefName":"%s","headRefOid":"%s","title":"t%s","url":"https://example.invalid/pull/%s"}' "$1" "$2" "$3" "$4" "$5" "$1" "$1"; }
sha() { (cd "$1" && git rev-parse "$2"); }

# Parent feat/a (open PR #29 on main), child feat/b (open PR #30 on feat/a).
R=$(newrepo p1); ( cd "$R" && git checkout -qb feat/a ); commit_at "$R" 1 a.py x
( cd "$R" && git checkout -qb feat/b ); commit_at "$R" 1 b.py y; ( cd "$R" && git checkout -q main )
ghdata "$R" "[$(pr 29 OPEN feat/a main "$(sha "$R" feat/a)"),$(pr 30 OPEN feat/b feat/a "$(sha "$R" feat/b)")]"
bc "$R" --prs
check "prs: a branch with an open child PR is flagged as a base (do not delete)" bash -c 'printf "%s" "$1" | grep -E "feat/a.*#30" | grep -qi "base of"' _ "$OUT"

# Parent merged with a merge commit: child should be retargeted to main.
R=$(newrepo p2); ( cd "$R" && git checkout -qb feat/a ); commit_at "$R" 1 a.py x
( cd "$R" && git checkout -qb feat/b ); commit_at "$R" 1 b.py y
( cd "$R" && git checkout -q main && git merge -q --no-ff feat/a -m "Merge #29" )
ghdata "$R" "[$(pr 29 MERGED feat/a main "$(sha "$R" feat/a)"),$(pr 30 OPEN feat/b feat/a "$(sha "$R" feat/b)")]"
bc "$R" --prs
check "prs: parent merged -> child must be retargeted, with the command" contains "$OUT" "gh pr edit 30 --base main"
check "prs: parent branch kept alive by its dependent is named" bash -c 'printf "%s" "$1" | grep -E "feat/a" | grep -qiE "keep|dependent"' _ "$OUT"

# Parent squash-merged: main has a new commit, parent head not in main.
R=$(newrepo p3); ( cd "$R" && git checkout -qb feat/a ); commit_at "$R" 1 a.py x
( cd "$R" && git checkout -qb feat/b ); commit_at "$R" 1 b.py y
( cd "$R" && git checkout -q main && git merge -q --squash feat/a && git commit -qm "squash #29" )
ghdata "$R" "[$(pr 29 MERGED feat/a main "$(sha "$R" feat/a)"),$(pr 30 OPEN feat/b feat/a "$(sha "$R" feat/b)")]"
bc "$R" --prs
check "prs: parent squash-merged -> child needs a rebuild onto main" bash -c 'printf "%s" "$1" | grep -E "#30" | grep -qiE "rebuild|squash"' _ "$OUT"
check "prs: --prs exits 1 when there is something to act on" bash -c '[ "$1" -eq 1 ]' _ "$RC"

# Contaminated child: PR #30 targets main but contains open parent #29's commits.
R=$(newrepo p4); ( cd "$R" && git checkout -qb feat/a ); commit_at "$R" 1 a.py x
( cd "$R" && git checkout -qb feat/b ); commit_at "$R" 1 b.py y; ( cd "$R" && git checkout -q main )
ghdata "$R" "[$(pr 29 OPEN feat/a main "$(sha "$R" feat/a)"),$(pr 30 OPEN feat/b main "$(sha "$R" feat/b)")]"
bc "$R" --prs
check "prs: child on main carrying an open parent's commits -> contaminated" bash -c 'printf "%s" "$1" | grep -E "#30" | grep -qi "contaminated"' _ "$OUT"

# Clean graph.
R=$(newrepo p5); ( cd "$R" && git checkout -qb feat/a ); commit_at "$R" 1 a.py x; ( cd "$R" && git checkout -q main )
ghdata "$R" "[$(pr 29 OPEN feat/a main "$(sha "$R" feat/a)")]"
bc "$R" --prs
check "prs: nothing to act on -> exit 0" bash -c '[ "$1" -eq 0 ] && printf "%s" "$2" | grep -qi "no pull-request issues"' _ "$RC" "$OUT"

R=$(newrepo p6); ghdata "$R" '[]'
OUT="$(cd "$R" && PATH="$WORK/bin:$PATH" FAKE_GH_DIR="$R/.gh" FAKE_GH_FAIL=1 "$BC" --prs 2>&1)"; RC=$?
check "prs: GitHub unreachable -> exit 2, says it cannot verify" bash -c '[ "$1" -eq 2 ] && printf "%s" "$2" | grep -qi "cannot verify"' _ "$RC" "$OUT"

# ──────────────────────────────────────────────
# Shared library
# ──────────────────────────────────────────────
check "lib: scripts/lib/pr-graph.sh exists and defines prg_open_dependents" bash -c 'grep -q "^prg_open_dependents()" "$1/scripts/lib/pr-graph.sh"' _ "$ROOT"
check "lib: branch-delete-guard.sh uses the shared lookup" bash -c 'grep -q "lib/pr-graph.sh" "$1/scripts/branch-delete-guard.sh"' _ "$ROOT"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
