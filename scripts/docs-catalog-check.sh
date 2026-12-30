#!/usr/bin/env bash
# docs-catalog-check.sh - check that the user docs still describe what the repo ships.
#
# Why: the README used to hold hand-written copies of the steering, hook, prompt, agent,
# skill and script lists. They drifted: whole hooks and skills were never listed. The
# lists now live in two reference pages and stay hand-written, because their
# descriptions say more than the source metadata does. This script guards them instead
# of generating them.
#
# Checks:
#   1. Counts in README.md (steering files, hooks, review prompts, agents, skills)
#      equal the number of files on disk.
#   2. Every steering file, hook, prompt, agent, skill and script is named in
#      docs/references/project-structure.md.
#   3. Every steering file is named in docs/references/catalog.md.
# Hook rows in catalog.md use display names, so they are not checked here.
#
# Maintainer tool: run before a release. Not shipped by the installers.
#
# Usage: bash scripts/docs-catalog-check.sh [ROOT]
# Exit:  0 in sync, 1 drift found, 2 a required file is missing.
set -uo pipefail

ROOT="${1:-.}"
cd "$ROOT" || exit 2
README="README.md"
TREE="docs/references/project-structure.md"
CATALOG="docs/references/catalog.md"
DRIFT=0

for f in "$README" "$TREE" "$CATALOG"; do
  [ -f "$f" ] || { echo "MISSING  $f"; exit 2; }
done

# drift MESSAGE - print one finding and remember that the check failed.
drift() { echo "DRIFT  $1"; DRIFT=$((DRIFT + 1)); }

# count_check LABEL ACTUAL - README must say "[ACTUAL LABEL]" as link text.
count_check() {
  grep -qF "[$2 $1]" "$README" || drift "$README should say \"$2 $1\""
}
count_check "steering files" "$(find .kiro/steering -name '*.md' | wc -l | tr -d ' ')"
count_check "hooks"          "$(find .kiro/hooks -name '*.json' | wc -l | tr -d ' ')"
count_check "review prompts" "$(find .kiro/prompts -name '*.md' | wc -l | tr -d ' ')"
count_check "agents"         "$(find .kiro/agents -name '*.json' | wc -l | tr -d ' ')"
count_check "skills"         "$(find .kiro/skills -name 'SKILL.md' | wc -l | tr -d ' ')"

# listed NAME FILE - succeed if FILE names NAME as a whole entry. The name must be
# preceded by a space, slash or bracket and followed by a space, slash, bracket or
# line end, so "review-ux" does not match "review-ux-live.md".
listed() {
  local re
  re="$(printf '%s' "$1" | sed 's/[.]/\\./g')"
  grep -qE "(^|[[:space:]/[])${re}([[:space:]/]|\]|$)" "$2"
}

while read -r path; do
  case "$path" in
    .kiro/hooks/*)  name="$(basename "$path" .json)" ;;
    .kiro/skills/*) name="$(basename "$(dirname "$path")")" ;;
    *)              name="$(basename "$path")" ;;
  esac
  listed "$name" "$TREE" || drift "$path is not listed in $TREE"
  case "$path" in
    .kiro/steering/*) listed "$name" "$CATALOG" || drift "$path is not listed in $CATALOG" ;;
  esac
done < <(find .kiro/steering .kiro/hooks .kiro/prompts .kiro/agents scripts -type f \
           \( -name '*.md' -o -name '*.json' -o -name '*.sh' -o -name '*.js' -o -path 'scripts/git-hooks/*' \)
         find .kiro/skills -name 'SKILL.md')

if [ "$DRIFT" -eq 0 ]; then echo "OK: docs match the repo"; exit 0; fi
echo "$DRIFT problem(s)"
exit 1
