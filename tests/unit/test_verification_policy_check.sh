#!/usr/bin/env bash
# test_verification_policy_check.sh - conformance tests for
# scripts/verification-policy-check.sh (task 57, TracePulse TRP-97 Phase A).
#
# Why this exists: TracePulse owns the verification-policy schema and parser; Kiro Rails
# owns what the policy profiles say and ships the policy file. Kiro Rails therefore needs
# its own, independent check that a policy file is one TracePulse would accept, so a
# template Kiro Rails ships can never be silently ignored or rejected at run time.
# Conformance rule from TracePulse schemas/README.md: accept exactly the fixtures the
# manifest marks valid and reject the rest.
#
# Fixtures: tests/fixtures/verification-policy/ (vendored, see SOURCE.txt).
# Extra cases below cover rules the fixtures do not (file size, non-JSON, number types).
#
# Usage: bash tests/unit/test_verification_policy_check.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="$ROOT/scripts/verification-policy-check.sh"
FIX="$ROOT/tests/fixtures/verification-policy"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-vpolicy.XXXXXX")"
PASSED=0
FAILED=0

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       output: ${OUT:-}" | head -3; fi
}
# run FILE: sets OUT and RC.
run() { OUT="$("$CHECK" "$1" 2>&1)"; RC=$?; }

# ──────────────────────────────────────────────
# TracePulse fixtures: accept exactly the valid ones
# ──────────────────────────────────────────────
check "fixtures: manifest present with 31 entries (schema 1.1)" bash -c '[ "$(jq ".fixtures|length" "$1/manifest.json")" -eq 31 ]' _ "$FIX"
while IFS=$'\t' read -r file valid note; do
  run "$FIX/$file"
  if [ "$valid" = true ]; then
    check "fixture $file is accepted ($note)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
  else
    check "fixture $file is rejected ($note)" bash -c '[ "$1" -eq 1 ]' _ "$RC"
  fi
done < <(jq -r '.fixtures[] | [.file, (.valid|tostring), .note] | @tsv' "$FIX/manifest.json")

# ──────────────────────────────────────────────
# Extra cases (rules in schemas/README.md not covered by a fixture)
# ──────────────────────────────────────────────
base() { jq -c '.' "$FIX/valid-minimal.json"; }
mk() { printf '%s\n' "$2" >"$WORK/$1.json"; echo "$WORK/$1.json"; }

run "$(mk notjson '{not json')"
check "extra: not JSON -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk array '[]')"
check "extra: top level not an object -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk float "$(base | jq -c '.profiles[0].max_age_hours = 24.5')")"
check "extra: non-integer max_age_hours -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk strage "$(base | jq -c '.profiles[0].max_age_hours = "24"')")"
check "extra: max_age_hours as a string -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk v0ci "$(base | jq -c '.profiles[0].tier = "V0" | .profiles[0].origin_required = "ci"')")"
check "extra: V0 with a stronger origin (ci) -> accepted" bash -c '[ "$1" -eq 0 ]' _ "$RC"
run "$(mk v3local "$(base | jq -c '.profiles[0].tier = "V3" | .profiles[0].origin_required = "local"')")"
check "extra: V3 with origin local -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk major2 "$(base | jq -c '.schema_version = "2.0"')")"
check "extra: major 2 -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk dupabsent "$(base | jq -c '.profiles[0].allow_absent = ["lockfiles","lockfiles"]')")"
check "extra: duplicate in allow_absent -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk filtersmissing "$(base | jq -c 'del(.profiles[0].match.allow_filters)')")"
check "extra: match.allow_filters missing -> rejected (schema requires it)" bash -c '[ "$1" -eq 1 ]' _ "$RC"
run "$(mk longarg "$(base | jq -c --arg a "$(printf 'x%.0s' $(seq 1 129))" '.profiles[0].match.argv_prefix = [$a]')")"
check "extra: argv element over 128 chars -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
big="$(base | jq -c --arg pad "$(head -c 70000 /dev/zero | tr '\0' 'a')" '.profiles[0].id = "a" | . + {}' )"
printf '%s\n%s\n' "$big" "$(head -c 70000 /dev/zero | tr '\0' ' ')" >"$WORK/big.json"
run "$WORK/big.json"
check "extra: file over 64 KB -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"
p101="$(base | jq -c '.profiles as $p | .profiles = [range(0;101) as $i | ($p[0] | .id = ("p\($i)"))]')"
run "$(mk p101 "$p101")"
check "extra: 101 profiles -> rejected" bash -c '[ "$1" -eq 1 ]' _ "$RC"

# ──────────────────────────────────────────────
# Usage and reporting
# ──────────────────────────────────────────────
run "$FIX/invalid-unknown-tier.json"
check "report: rejection names the rule that failed" bash -c 'printf "%s" "$1" | grep -qi "tier"' _ "$OUT"
OUT="$("$CHECK" 2>&1)"; RC=$?
check "usage: no file -> exit 2" bash -c '[ "$1" -eq 2 ]' _ "$RC"
OUT="$("$CHECK" "$WORK/none.json" 2>&1)"; RC=$?
check "usage: missing file -> exit 2" bash -c '[ "$1" -eq 2 ]' _ "$RC"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
