#!/usr/bin/env bash
# branch-delete-guard.sh - refuse to delete a remote branch while an open pull request
# targets it (KRL-82, EXP-055B section 3).
#
# Why this exists: on 2026-12-12 a stacked pull request was closed, unmerged, two
# seconds after the branch it targeted was merged and deleted. GitHub closes a pull
# request whose base branch disappears. Nothing checked for dependents first. This
# guard asks GitHub (`gh`) which open pull requests use the branch as their base and
# refuses the deletion until they are retargeted.
#
# What counts as a remote branch deletion (checked):
#   git push <remote> --delete|-d <branch>...      git push <remote> :<branch>
#   gh pr merge [<pr>] ... --delete-branch|-d       (the PR's head branch)
#   gh api -X|--method DELETE .../git/refs/heads/<branch>
# Left alone: `git branch -d|-D` (local only; it cannot close a pull request), and
# every other command. Only these command shapes trigger a GitHub call.
#
# Limits: words are split on whitespace, so text inside quotes or heredocs that looks
# like a deletion is also checked. That only costs a lookup, and blocks only when the
# named branch really has open dependents. Squash-merged parents and contaminated
# child diffs are KRL-72, not this script.
#
# Usage:
#   scripts/branch-delete-guard.sh --branch <name>      check one branch
#   scripts/branch-delete-guard.sh --command "<cmd>"    check every deletion in a command
#   scripts/branch-delete-guard.sh --hook               read a PreToolUse event on stdin
# Exit (--branch, --command): 0 allowed, 1 refused, 2 cannot verify (fail closed), 3 usage.
# Exit (--hook): 0 allowed, 2 blocked (reason on stderr). Both Claude Code and Kiro CLI
# read exit 2 from a PreToolUse hook as "block this call".
# Override: KR_ALLOW_BRANCH_DELETE=1 allows the deletion with a warning. Only the
# operator may set it, on their own words (No Self-Override); agents must not.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HOOK_INPUT="$SCRIPT_DIR/lib/hook-input.sh"

usage() { echo "usage: $0 --branch <name> | --command \"<cmd>\" | --hook" >&2; exit 3; }
command -v jq >/dev/null 2>&1 || { echo "branch-delete-guard: jq is required" >&2; exit 2; }

# ──────────────────────────────────────────────
# One branch
# ──────────────────────────────────────────────
# check_branch NAME: prints the verdict; returns 0 allowed, 1 refused, 2 cannot verify.
check_branch() {
  local b="${1#refs/heads/}" def open n base
  if [ "${KR_ALLOW_BRANCH_DELETE:-}" = 1 ]; then
    echo "WARNING: operator override KR_ALLOW_BRANCH_DELETE=1, deleting '$b' without checking dependents"
    return 0
  fi
  if ! def="$(gh repo view --json defaultBranchRef 2>/dev/null | jq -r '.defaultBranchRef.name // empty')"; then
    echo "cannot verify '$b': GitHub could not be asked for the default branch (gh failed)"; return 2
  fi
  if [ "$b" = "$def" ] || [ "$b" = main ] || [ "$b" = master ]; then
    echo "REFUSED: '$b' is the default branch; it is never deleted"; return 1
  fi
  if ! open="$(gh pr list --state open --base "$b" --json number,title,headRefName,url 2>/dev/null)" \
     || ! n="$(printf '%s' "$open" | jq 'length' 2>/dev/null)"; then
    echo "cannot verify '$b': GitHub could not be asked for open pull requests based on it (gh failed)"; return 2
  fi
  [ "$n" -eq 0 ] && { echo "ok: no open pull request targets '$b'"; return 0; }
  # Where dependents should go: the base of the branch's own PR, else the default branch.
  base="$(gh pr list --state all --head "$b" --json number,baseRefName 2>/dev/null | jq -r '.[0].baseRefName // empty' 2>/dev/null)"
  base="${base:-$def}"
  echo "REFUSED: $n open pull request(s) target '$b'. Deleting it would close them unmerged:"
  printf '%s' "$open" | jq -r '.[] | "  #\(.number) \(.title) (\(.headRefName)) \(.url)"'
  echo "Retarget each one first, then delete the branch:"
  printf '%s' "$open" | jq -r --arg base "$base" '.[] | "  gh pr edit \(.number) --base \($base)"'
  return 1
}

# ──────────────────────────────────────────────
# Find deletions in a command
# ──────────────────────────────────────────────
# deletions_in CMD: prints one target per line: "branch <name>" or "pr <selector>".
deletions_in() {
  local seg
  # Split on command separators so each simple command is read on its own.
  while IFS= read -r seg; do
    local -a w=(); read -ra w <<<"$seg"
    local i j n="${#w[@]}"
    for ((i = 0; i < n; i++)); do
      # git ... push ...
      if [ "${w[$i]}" = git ]; then
        for ((j = i + 1; j < n; j++)); do [ "${w[$j]}" = push ] && break; done
        [ "$j" -ge "$n" ] && continue
        local del=0 k t; local -a pos=()
        for ((k = j + 1; k < n; k++)); do
          t="${w[$k]}"
          case "$t" in
            --delete|-d) del=1 ;;
            -*) ;;
            :*) [ "${#t}" -gt 1 ] && echo "branch ${t#:}" ;;
            *) pos+=("$t") ;;
          esac
        done
        if [ "$del" -eq 1 ]; then
          for ((k = 1; k < ${#pos[@]}; k++)); do echo "branch ${pos[$k]}"; done
        fi
        break
      fi
      # gh pr merge ...
      if [ "${w[$i]}" = gh ] && [ "${w[$((i + 1))]:-}" = pr ] && [ "${w[$((i + 2))]:-}" = merge ]; then
        local del=0 sel="" k
        for ((k = i + 3; k < n; k++)); do
          case "${w[$k]}" in
            --delete-branch|-d) del=1 ;;
            -*) ;;
            *) [ -z "$sel" ] && sel="${w[$k]}" ;;
          esac
        done
        [ "$del" -eq 1 ] && echo "pr ${sel:-current}"
        break
      fi
      # gh api ... DELETE ... git/refs/heads/<branch>
      if [ "${w[$i]}" = gh ] && [ "${w[$((i + 1))]:-}" = api ]; then
        local isdel=0 ep="" k
        for ((k = i + 2; k < n; k++)); do
          case "${w[$k]}" in
            -XDELETE|--method=DELETE|-X=DELETE) isdel=1 ;;
            -X|--method) [ "${w[$((k + 1))]:-}" = DELETE ] && isdel=1 ;;
            *git/refs/heads/*) ep="${w[$k]}" ;;
          esac
        done
        [ "$isdel" -eq 1 ] && [ -n "$ep" ] && echo "branch ${ep#*git/refs/heads/}"
        break
      fi
    done
  done < <(printf '%s\n' "$1" | sed -E 's/(&&|\|\||;|\|)/\n/g')
}

# check_command CMD: checks every deletion found; returns the worst verdict.
check_command() {
  local kind target b rc worst=0 head
  while read -r kind target; do
    [ -n "$kind" ] || continue
    if [ "$kind" = pr ]; then
      if [ "$target" = current ]; then head="$(gh pr view --json headRefName 2>/dev/null | jq -r '.headRefName // empty')"
      else head="$(gh pr view "$target" --json headRefName 2>/dev/null | jq -r '.headRefName // empty')"; fi
      if [ -z "$head" ]; then echo "cannot verify: could not read the head branch of pull request '$target'"; rc=2
      else check_branch "$head"; rc=$?; fi
    else
      b="$target"; check_branch "$b"; rc=$?
    fi
    # Refused (1) outranks cannot-verify (2): report the definite problem.
    if [ "$rc" -eq 1 ]; then worst=1; elif [ "$rc" -eq 2 ] && [ "$worst" -eq 0 ]; then worst=2; fi
  done < <(deletions_in "$1")
  return "$worst"
}

# ──────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────
case "${1:-}" in
  --branch) [ -n "${2:-}" ] || usage; check_branch "$2"; exit $? ;;
  --command) [ -n "${2:-}" ] || usage; check_command "$2"; exit $? ;;
  --hook)
    cmd="$(bash "$HOOK_INPUT" tool_command 2>/dev/null)" || exit 0
    [ -n "$cmd" ] || exit 0
    out="$(check_command "$cmd")"; rc=$?
    [ "$rc" -eq 0 ] && exit 0
    { echo "BLOCKED by branch-delete-guard (KRL-82):"; echo "$out"; } >&2
    exit 2 ;;
  *) usage ;;
esac
