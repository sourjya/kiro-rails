#!/usr/bin/env bash
# pr-graph.sh - shared GitHub pull-request lookups for branch governance scripts
# (task 72, EXP-055B section 3). Sourced, not run.
#
# Why this exists: three scripts need the same facts about pull requests. The branch
# delete guard (task 82) needs "which open PRs target this branch". branch-check.sh
# --prs (task 72) needs the whole PR graph. integration-advice.sh (task 83) will need
# both. One place for the `gh` calls keeps their fields and failure handling the same.
#
# Every function returns 2 when GitHub cannot be asked, so callers can fail closed.
#
# Functions:
#   prg_default_branch             print the repo's default branch
#   prg_open_dependents BRANCH     print JSON array of open PRs whose base is BRANCH
#   prg_own_pr_base BRANCH         print the base branch of BRANCH's own PR (any state)
#   prg_all                        print JSON array of recent PRs (all states)

# Most PRs any one check needs to look at. Large enough for a busy repo's open set.
PRG_LIMIT="${PRG_LIMIT:-300}"

# prg_default_branch: the repository default branch, e.g. main.
prg_default_branch() {
  local out
  out="$(gh repo view --json defaultBranchRef 2>/dev/null)" || return 2
  printf '%s' "$out" | jq -r '.defaultBranchRef.name // empty' 2>/dev/null || return 2
}

# prg_open_dependents BRANCH: open pull requests whose base branch is BRANCH.
prg_open_dependents() {
  local out
  out="$(gh pr list --state open --base "$1" --json number,title,headRefName,url 2>/dev/null)" || return 2
  printf '%s' "$out" | jq -e 'type == "array"' >/dev/null 2>&1 || return 2
  printf '%s' "$out"
}

# prg_own_pr_base BRANCH: the base of the newest PR whose head is BRANCH; empty if none.
prg_own_pr_base() {
  gh pr list --state all --head "$1" --json number,baseRefName 2>/dev/null \
    | jq -r '.[0].baseRefName // empty' 2>/dev/null
}

# prg_all: recent pull requests in every state, with the fields the graph checks use.
prg_all() {
  local out
  out="$(gh pr list --state all --limit "$PRG_LIMIT" \
         --json number,state,headRefName,baseRefName,headRefOid,title,url 2>/dev/null)" || return 2
  printf '%s' "$out" | jq -e 'type == "array"' >/dev/null 2>&1 || return 2
  printf '%s' "$out"
}
