#!/usr/bin/env bash
# push-cadence-guard.sh - git pre-push check: a docs-only push to a branch that
# already exists on the remote waits and rides along with the next code push
# (task 77, EXP-055B section 2).
#
# Why this exists: agents kept pushing docs-only commits by themselves to branches
# with an open pull request, and each push re-ran the full hosted CI. A rule in
# steering was not enough, so this is a deterministic check that works for every
# agent and for people, because git itself runs it.
#
# Decision per pushed ref (git gives one stdin line per ref:
#   <local ref> <local sha> <remote ref> <remote sha>):
#   - deletion (local sha all zeros)            -> not this guard's business, allow
#   - new remote branch (remote sha all zeros)  -> allow (one CI run for a new PR)
#   - remote tip not in the local repo          -> cannot tell, allow with a warning
#   - every changed path is docs                -> refuse, unless an exception holds
#   - otherwise                                 -> allow
# Docs: Markdown or reStructuredText files anywhere, plus everything under docs/.
# NOT docs (pushed normally): agent rule files (CLAUDE.md, CLAUDE.local.md, AGENTS.md,
# GEMINI.md); anything under .kiro/, .claude/, .codex/, .opencode/, .github/ (agent or
# CI behaviour) or tests/ and test/ (test input); plain .txt (requirements.txt is a
# dependency list); and every unknown file type.
# Exceptions:
#   - a commit in the range carries the trailer `Unblocks: <TICKET>`: a named ticket
#     or repo is waiting on this docs, contract or fixture change (blocked consumer);
#   - KR_ALLOW_DOCS_PUSH=1, set by the operator on their own words. Agents must not
#     set it on their own judgment (No Self-Override).
#
# Usage: called by git as `pre-push <remote> <url>` (see scripts/git-hooks/pre-push).
# Exit:  0 allow, 1 refuse, 2 malformed input.
set -uo pipefail

ZERO_RE='^0+$'

# is_docs PATH: true when the path is documentation only.
is_docs() {
  local p="$1" base="${1##*/}"
  # Rule, CI and test directories change behaviour even when the file is Markdown.
  case "$p" in .kiro/*|.claude/*|.codex/*|.opencode/*|.github/*|tests/*|test/*) return 1 ;; esac
  case "$base" in CLAUDE.md|CLAUDE.local.md|AGENTS.md|GEMINI.md) return 1 ;; esac
  case "$p" in docs/*) return 0 ;; esac
  # Plain .txt is not docs: requirements.txt and similar are dependency lists.
  case "$base" in *.md|*.markdown|*.rst) return 0 ;; esac
  return 1
}

worst=0
while read -r lref lsha rref rsha; do
  [ -n "${lref:-}" ] || continue
  if [ -z "${rsha:-}" ] || ! printf '%s' "$lsha" | grep -qE '^[0-9a-f]{40,64}$' \
     || ! printf '%s' "$rsha" | grep -qE '^[0-9a-f]{40,64}$'; then
    echo "push-cadence-guard: cannot read pre-push input line: $lref $lsha ${rref:-} ${rsha:-}" >&2; exit 2
  fi
  printf '%s' "$lsha" | grep -qE "$ZERO_RE" && continue           # deletion
  printf '%s' "$rsha" | grep -qE "$ZERO_RE" && continue           # new remote branch
  if ! git cat-file -e "$rsha^{commit}" 2>/dev/null; then
    echo "push-cadence-guard: cannot tell what $rref adds (remote tip $rsha is not in this repo); allowing" >&2
    continue
  fi
  files="$(git diff --name-only "$rsha" "$lsha")"
  [ -n "$files" ] || continue
  all_docs=1
  while IFS= read -r f; do is_docs "$f" || { all_docs=0; break; }; done <<<"$files"
  [ "$all_docs" -eq 1 ] || continue
  blocked="$(git log --format='%(trailers:key=Unblocks,valueonly,separator=%x20)' "$rsha..$lsha" | tr -s ' \n' ' ' | sed 's/^ *//; s/ *$//')"
  if [ -n "$blocked" ]; then
    echo "push-cadence-guard: docs-only push to $rref allowed: it unblocks $blocked" >&2; continue
  fi
  if [ "${KR_ALLOW_DOCS_PUSH:-}" = 1 ]; then
    echo "push-cadence-guard: WARNING operator override KR_ALLOW_DOCS_PUSH=1, docs-only push to $rref allowed" >&2; continue
  fi
  {
    echo "push-cadence-guard: REFUSED docs-only push to $rref (it already exists on the remote)."
    echo "  A push here re-runs the pull request's CI for docs alone. Keep the commit local:"
    echo "  it will ride along with the next code push or the next batch."
    echo "  If a ticket or repo is blocked waiting for it, add a trailer to the commit:"
    echo "    git commit --amend --trailer 'Unblocks: <TICKET>'"
  } >&2
  worst=1
done
exit "$worst"
