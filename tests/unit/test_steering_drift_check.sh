#!/usr/bin/env bash
# test_steering_drift_check.sh - tests for scripts/steering-drift-check.sh (task 89, downstream request A).
#
# Why this exists: projects keep copies of Kiro Rails steering files. A copy edited by
# hand (a downstream app's git-and-focus-discipline.md differed by 68 diff lines) never gets Kiro
# Rails fixes, and nothing noticed. The check compares each managed steering file with
# the copy at the installed version and with upstream main.
#
# How it works: a fake upstream tree under $WORK/up/<ref>/.kiro/steering/ is served
# through a file:// base URL (KIRO_RAILS_RAW_BASE), the same way install.sh can use a
# local base. No network.
#
# Usage: bash tests/unit/test_steering_drift_check.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="$ROOT/scripts/steering-drift-check.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-drift.XXXXXX")"
PASSED=0
FAILED=0

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       output: ${OUT:-}" | head -6; fi
}
contains() { printf '%s' "$1" | grep -qE -- "$2"; }

# upstream REF FILE TEXT: put a steering file in the fake upstream at REF.
upstream() { mkdir -p "$WORK/up/$1/.kiro/steering"; printf '%s\n' "$3" >"$WORK/up/$1/.kiro/steering/$2"; }
# project NAME: a project installed at v0.20.2 with a.md and b.md and the overrides file.
project() {
  local p="$WORK/$1"; mkdir -p "$p/.kiro/steering"
  echo "0.20.2" >"$p/.kiro/.kiro-rails-version"
  printf '%s\n' "rule A v1" >"$p/.kiro/steering/a.md"
  printf '%s\n' "rule B v1" >"$p/.kiro/steering/b.md"
  printf '%s\n' "my project values" >"$p/.kiro/steering/user-project-overrides.md"
  echo "$p"
}
# run PROJECT ARGS...: sets OUT and RC.
run() { local p="$1"; shift; OUT="$(cd "$p" && KIRO_RAILS_RAW_BASE="file://$WORK/up" "$CHECK" "$@" 2>&1)"; RC=$?; }

upstream v0.20.2 a.md "rule A v1"; upstream v0.20.2 b.md "rule B v1"; upstream v0.20.2 user-project-overrides.md "template"
upstream main a.md "rule A v1"; upstream main b.md "rule B v2"; upstream main user-project-overrides.md "template"

P=$(project p1); printf '%s\n' "rule B v2" >"$WORK/up/main/.kiro/steering/b.md"
cp "$WORK/up/main/.kiro/steering/b.md" "$WORK/up/main/.kiro/steering/b.md.keep"
run "$P"
check "unchanged file -> OK" contains "$OUT" "a.md[[:space:]]+OK"
check "unchanged locally but upstream main moved -> BEHIND" contains "$OUT" "b.md[[:space:]]+BEHIND"
check "BEHIND alone is informational -> exit 0" bash -c '[ "$1" -eq 0 ]' _ "$RC"
check "the overrides file is never compared" bash -c '! printf "%s" "$1" | grep -q "user-project-overrides"' _ "$OUT"
run "$P" --strict
check "--strict makes BEHIND fail -> exit 1" bash -c '[ "$1" -eq 1 ]' _ "$RC"

P=$(project p2); printf '%s\n' "rule A edited by hand" >"$P/.kiro/steering/a.md"
run "$P"
check "file edited locally (differs from installed version) -> DRIFTED, exit 1" bash -c '[ "$1" -eq 1 ] && printf "%s" "$2" | grep -Eq "a.md[[:space:]]+DRIFTED"' _ "$RC" "$OUT"
check "drift report says how to see the difference" contains "$OUT" "diff"

P=$(project p3); printf '%s\n' "only here" >"$P/.kiro/steering/local-rule.md"
run "$P"
check "a project-only steering file -> LOCAL-ONLY, not an error" bash -c '[ "$1" -eq 0 ] && printf "%s" "$2" | grep -Eq "local-rule.md[[:space:]]+LOCAL-ONLY"' _ "$RC" "$OUT"

P=$(project p4); run "$P" --no-latest
check "--no-latest skips upstream main (no BEHIND)" bash -c '! printf "%s" "$1" | grep -q BEHIND' _ "$OUT"

P=$(project p5); upstream v1.0.0 a.md "rule A v1"; upstream v1.0.0 b.md "rule B v1"
run "$P" --ref v1.0.0
check "--ref compares against another upstream ref" contains "$OUT" "v1.0.0"

P=$(project p6); rm "$P/.kiro/.kiro-rails-version"
run "$P"
check "no installed-version file -> cannot verify, exit 2" bash -c '[ "$1" -eq 2 ]' _ "$RC"

P=$(project p7); echo "9.9.9" >"$P/.kiro/.kiro-rails-version"
run "$P"
check "installed version not found upstream -> cannot verify, exit 2" bash -c '[ "$1" -eq 2 ] && printf "%s" "$2" | grep -qi "cannot verify"' _ "$RC" "$OUT"

OUT="$(cd "$WORK" && "$CHECK" 2>&1)"; RC=$?
check "not a Kiro Rails project (no .kiro/steering) -> exit 2" bash -c '[ "$1" -eq 2 ]' _ "$RC"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
