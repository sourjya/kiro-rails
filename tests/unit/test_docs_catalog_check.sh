#!/usr/bin/env bash
# test_docs_catalog_check.sh - scripts/docs-catalog-check.sh finds docs drift.
#
# Why: the check is only useful if it fails when a unit is added without docs. Each
# case copies the parts of the repo the script reads, breaks one thing, and checks both
# the exit code and the message.
#
# Usage: bash tests/unit/test_docs_catalog_check.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/docs-catalog-check.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASSED=0
FAILED=0

# fresh NAME - copy the inputs into a new directory and print its path.
fresh() {
  local d="$WORK/$1"
  mkdir -p "$d/docs"
  cp -R "$ROOT/.kiro" "$ROOT/scripts" "$ROOT/README.md" "$d/"
  cp -R "$ROOT/docs/references" "$d/docs/"
  echo "$d"
}

# expect NAME DIR EXIT TEXT - run the script on DIR and compare exit code and output.
expect() {
  local out rc
  out="$(bash "$SCRIPT" "$2" 2>&1)"; rc=$?
  if [ "$rc" -eq "$3" ] && printf '%s' "$out" | grep -qF "$4"; then
    PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else
    FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- exit $rc: $out"
  fi
}

echo "test_docs_catalog_check.sh"
D="$(fresh clean)";   expect "repo as committed is in sync" "$D" 0 "OK"
D="$(fresh hook)";    echo '{}' >"$D/.kiro/hooks/new-hook.json"
expect "unlisted hook is reported" "$D" 1 ".kiro/hooks/new-hook.json is not listed"
expect "stale hook count is reported" "$D" 1 "README.md should say"
D="$(fresh prefix)";  echo x >"$D/scripts/check.sh"
expect "a name that is only part of a listed name is reported" "$D" 1 "scripts/check.sh is not listed"
D="$(fresh skill)";   mkdir -p "$D/.kiro/skills/new-skill"; echo x >"$D/.kiro/skills/new-skill/SKILL.md"
expect "unlisted skill is reported" "$D" 1 "new-skill/SKILL.md is not listed"
D="$(fresh nofile)";  rm "$D/docs/references/catalog.md"
expect "missing reference page exits 2" "$D" 2 "MISSING"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
