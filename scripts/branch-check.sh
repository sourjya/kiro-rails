#!/bin/bash
# branch-check.sh - detect branch collisions before they become duplicate-divergent files.
#
# Branch sprawl's worst symptom is two unmerged branches editing the same files
# and silently diverging into duplicate-but-different versions. This surfaces
# that signal early.
#
# Usage:
#   bash scripts/branch-check.sh <area>   # BEFORE branching: does any branch already touch <area>?
#   bash scripts/branch-check.sh          # no args: which other unmerged branches edit the files I'm editing?
#   bash scripts/branch-check.sh --status                 # staleness of every local branch (task 72)
#   bash scripts/branch-check.sh --can-branch-from <b>    # may a new task branch start from <b>?
#   bash scripts/branch-check.sh --prs                    # pull-request graph problems (needs gh)
#
# --status (EXP-055 section 3.2 divergence control), per local branch:
#   age=Nd       days since the branch's newest commit
#   behind=N     commits on main the branch does not have
#   behind_days  days since the oldest of those commits (how long the branch has been out of date)
#   verdict      OK | WARN (>= KR_WARN_BEHIND_DAYS days, default 3, or >= KR_WARN_BEHIND_COMMITS
#                commits, default 50) | BLOCK (>= KR_BLOCK_BEHIND_DAYS days, default 7) |
#                MERGED-ALIVE (fully merged into main but still present: delete it) |
#                NEW (no commits yet; a fast-forward-merged branch also shows as NEW)
#   Exit 1 if any branch is BLOCK.
# --prs (EXP-055B section 3) reads the PR graph through scripts/lib/pr-graph.sh and reports:
#   base of open PRs (never delete), parent merged (retarget the child), parent squash-merged
#   (rebuild the child onto main), and contaminated children (a PR on main that carries an open
#   parent's commits). Exit 0 nothing to act on, 1 something to act on, 2 cannot verify.
#
# See .kiro/steering/git-and-focus-discipline.md
set -uo pipefail

MAIN="${MAIN_BRANCH:-main}"
AREA="${1:-}"
# Defaults from EXP-055 section 3.2; overridable per project.
WARN_DAYS="${KR_WARN_BEHIND_DAYS:-3}"
WARN_COMMITS="${KR_WARN_BEHIND_COMMITS:-50}"
BLOCK_DAYS="${KR_BLOCK_BEHIND_DAYS:-7}"

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "Not a git repository."
  exit 1
fi

# branch_state B: prints "verdict age behind behind_days" for branch B against MAIN.
branch_state() {
  local b="$1" now ahead behind oldest bdays age verdict
  now="$(date +%s)"
  ahead="$(git rev-list --count "$MAIN..$b" 2>/dev/null || echo 0)"
  behind="$(git rev-list --count "$b..$MAIN" 2>/dev/null || echo 0)"
  bdays=0
  if [ "$behind" -gt 0 ]; then
    oldest="$(git log --format=%ct "$b..$MAIN" | sort -n | head -1)"
    bdays=$(( (now - oldest) / 86400 ))
  fi
  age=$(( (now - $(git log -1 --format=%ct "$b")) / 86400 ))
  # No commits of its own. If its tip sits on main's own first-parent line it is a new
  # branch that has not started yet (NEW); otherwise it came into main through a merge
  # and is merged but still present (MERGED-ALIVE). A fast-forward merge also looks NEW.
  # grep must read the whole list: `grep -q` exits early, rev-list then gets SIGPIPE and
  # pipefail turns that into a false "not found" on long histories.
  if [ "$ahead" -eq 0 ] && [ -n "$(git rev-list --first-parent "$MAIN" | grep -x "$(git rev-parse "$b")")" ]; then verdict=NEW
  elif [ "$ahead" -eq 0 ]; then verdict=MERGED-ALIVE
  elif [ "$bdays" -ge "$BLOCK_DAYS" ]; then verdict=BLOCK
  elif [ "$bdays" -ge "$WARN_DAYS" ] || [ "$behind" -ge "$WARN_COMMITS" ]; then verdict=WARN
  else verdict=OK; fi
  echo "$verdict $age $behind $bdays"
}

# ── Mode: --status ──────────────────────────────────────────────────────────────
if [ "$AREA" = "--status" ]; then
  worst=0
  printf '%-40s %s\n' "branch" "state"
  for b in $(git for-each-ref --format='%(refname:short)' refs/heads | grep -vx "$MAIN"); do
    read -r v age behind bdays < <(branch_state "$b")
    printf '%-40s %-12s age=%sd behind=%s behind_days=%s\n' "$b" "$v" "$age" "$behind" "$bdays"
    [ "$v" = BLOCK ] && worst=1
  done
  exit "$worst"
fi

# ── Mode: --can-branch-from <b> ─────────────────────────────────────────────────
if [ "$AREA" = "--can-branch-from" ]; then
  src="${2:-}"
  [ -n "$src" ] || { echo "usage: $0 --can-branch-from <branch>"; exit 2; }
  [ "$src" = "$MAIN" ] && { echo "ok: branching from $MAIN"; exit 0; }
  git rev-parse --verify -q "$src" >/dev/null || { echo "no such branch: $src"; exit 2; }
  read -r v age behind bdays < <(branch_state "$src")
  if [ "$v" = BLOCK ]; then
    echo "BLOCKED: '$src' has been missing main commits for $bdays days (limit $BLOCK_DAYS)."
    echo "Sync it first:  git checkout $src && git merge $MAIN"
    exit 1
  fi
  echo "ok: '$src' is $v (behind=$behind, behind_days=$bdays)"
  exit 0
fi

# ── Mode: --prs ─────────────────────────────────────────────────────────────────
if [ "$AREA" = "--prs" ]; then
  # shellcheck source=lib/pr-graph.sh
  . "$(cd "$(dirname "$0")" && pwd)/lib/pr-graph.sh"
  if ! all="$(prg_all)"; then
    echo "cannot verify: GitHub could not be asked for pull requests (gh failed)"; exit 2
  fi
  found=0
  # Rows: number state head base headOid
  rows="$(printf '%s' "$all" | jq -r '.[] | [.number, .state, .headRefName, .baseRefName, .headRefOid] | @tsv')"
  # 1. Branches that open PRs build on (excluding main): never delete them.
  while IFS=$'\t' read -r n state head base oid; do
    [ "$state" = OPEN ] && [ "$base" != "$MAIN" ] || continue
    pstate="$(printf '%s' "$all" | jq -r --arg b "$base" '[.[] | select(.headRefName == $b)][0].state // "NONE"')"
    poid="$(printf '%s' "$all" | jq -r --arg b "$base" '[.[] | select(.headRefName == $b)][0].headRefOid // empty')"
    pnum="$(printf '%s' "$all" | jq -r --arg b "$base" '[.[] | select(.headRefName == $b)][0].number // empty')"
    if [ "$pstate" = MERGED ]; then
      found=1
      if [ -n "$poid" ] && git merge-base --is-ancestor "$poid" "$MAIN" 2>/dev/null; then
        echo "RETARGET  #$n ($head) targets '$base', whose PR #$pnum is merged: gh pr edit $n --base $MAIN"
        echo "KEEP      '$base' is kept alive only by dependent #$n; delete it after the retarget"
      else
        echo "REBUILD   #$n ($head) builds on '$base', whose PR #$pnum was squash-merged or rebased."
        echo "          Its old commits are not in $MAIN: rebuild the child onto $MAIN, then retarget"
      fi
    else
      echo "BASE      '$base' is the base of open #$n ($head): do not delete it"
    fi
  done <<<"$rows"
  # 2. Contaminated children: an open PR on main whose head contains another open PR's head.
  while IFS=$'\t' read -r n state head base oid; do
    [ "$state" = OPEN ] && [ "$base" = "$MAIN" ] && [ -n "$oid" ] || continue
    while IFS=$'\t' read -r n2 state2 head2 _ oid2; do
      [ "$state2" = OPEN ] && [ "$n2" != "$n" ] && [ -n "$oid2" ] || continue
      [ "$oid2" = "$oid" ] && continue
      git cat-file -e "$oid^{commit}" 2>/dev/null && git cat-file -e "$oid2^{commit}" 2>/dev/null || continue
      if git merge-base --is-ancestor "$oid2" "$oid" 2>/dev/null && ! git merge-base --is-ancestor "$oid2" "$MAIN" 2>/dev/null; then
        found=1
        echo "CONTAMINATED  #$n ($head) targets $MAIN but carries the commits of open #$n2 ($head2)."
        echo "              Merge #$n2 first, or stack #$n on '$head2', or remove those commits"
      fi
    done <<<"$rows"
  done <<<"$rows"
  [ "$found" -eq 0 ] && echo "ok: no pull-request issues found"
  exit "$found"
fi

# Branches that are NOT yet fully merged into main (excluding main itself).
unmerged_branches() {
  local b
  for b in $(git for-each-ref --format='%(refname:short)' refs/heads | grep -vx "$MAIN"); do
    git merge-base --is-ancestor "$b" "$MAIN" 2>/dev/null && continue
    echo "$b"
  done
}

# ── Mode 1: check a named area before creating a branch ────────────────────────
if [ -n "$AREA" ]; then
  echo "Branches whose name matches '$AREA':"
  matches=$(git branch --all --list "*$AREA*" | sed 's/^/  /')
  [ -n "$matches" ] && echo "$matches" || echo "  (none)"
  echo ""
  echo "Files matching '$AREA' touched by unmerged branches:"
  found=0
  while IFS= read -r b; do
    [ -z "$b" ] && continue
    files=$(git diff --name-only "$MAIN...$b" 2>/dev/null | grep -i "$AREA")
    if [ -n "$files" ]; then
      found=1
      echo "  [$b] (last commit $(git log -1 --format='%ci' "$b" 2>/dev/null)):"
      echo "$files" | sed 's/^/      /'
    fi
  done < <(unmerged_branches)
  [ "$found" -eq 0 ] && echo "  none - safe to create a new branch for '$AREA'."
  exit 0
fi

# ── Mode 2: compare the current branch's files against other unmerged branches ─
CURRENT=$(git branch --show-current)
if [ -z "$CURRENT" ] || [ "$CURRENT" = "$MAIN" ]; then
  echo "On '$CURRENT'. Switch to a feature branch, or pass an <area> to check before branching."
  exit 0
fi

mine=$( { git diff --name-only "$MAIN...$CURRENT" 2>/dev/null
          git diff --name-only 2>/dev/null
          git diff --name-only --cached 2>/dev/null; } | sort -u | grep -v '^$')
if [ -z "$mine" ]; then
  echo "No changed files on '$CURRENT' vs $MAIN yet."
  exit 0
fi

echo "Files changed on '$CURRENT':"
echo "$mine" | sed 's/^/  /'
echo ""
echo "Other unmerged branches that also touch these files:"
collision=0
while IFS= read -r b; do
  [ -z "$b" ] || [ "$b" = "$CURRENT" ] && continue
  theirs=$(git diff --name-only "$MAIN...$b" 2>/dev/null | sort -u)
  overlap=$(comm -12 <(echo "$mine") <(echo "$theirs"))
  if [ -n "$overlap" ]; then
    collision=1
    echo "  ⚠️  [$b] (last commit $(git log -1 --format='%ci' "$b" 2>/dev/null)) overlaps on:"
    echo "$overlap" | sed 's/^/        /'
  fi
done < <(unmerged_branches)
[ "$collision" -eq 0 ] && echo "  none - no divergence risk detected."
