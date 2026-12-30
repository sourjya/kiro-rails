#!/usr/bin/env bash
# test_governance_inventory.sh - tests for scripts/governance-inventory.sh (task 60).
#
# Why: task 59 (progressive governance loading) needs every mandatory rule mapped to
# a layer, module and trigger before any steering is restructured. The inventory
# script lists every governance unit (steering `##` section, hook, review prompt,
# skill) and its --check mode proves the hand-written classification file covers
# all of them, with nothing stale. These tests pin that behaviour on a small
# fixture tree (tests/fixtures/governance-inventory/).
#
# Usage: bash tests/unit/test_governance_inventory.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/governance-inventory.sh"
FIXTURE="$ROOT/tests/fixtures/governance-inventory"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-governance-inventory.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0

# check NAME RESULT DETAIL - record one assertion (RESULT 0 = pass).
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

# row ID - print the TSV row whose first column is ID (empty if absent).
row() { awk -F'\t' -v id="$1" '$1 == id' "$WORK/out.tsv"; }

# col ID N - print column N of the row for ID.
col() { row "$1" | cut -f"$2"; }

bash "$SCRIPT" "$FIXTURE" > "$WORK/out.tsv" 2> "$WORK/err.txt"
RC=$?

echo "test_governance_inventory.sh - script: $SCRIPT"

if [ "$RC" -eq 0 ] && [ "$(head -1 "$WORK/out.tsv")" = "$(printf 'id\tkind\tsource\tload\twords\tmarker\theading')" ]; then r=0; else r=1; fi
check "emits a TSV header and exits 0" "$r" "rc=$RC header=$(head -1 "$WORK/out.tsv")"

if [ "$(col 'steering:alpha#testing-rules-mandatory' 4)" = "always" ]; then r=0; else r=1; fi
check "steering section carries the file's inclusion mode" "$r" "load=$(col 'steering:alpha#testing-rules-mandatory' 4)"

if [ "$(col 'steering:alpha#testing-rules-mandatory' 5)" = "4" ]; then r=0; else r=1; fi
check "counts words in the section body, heading excluded" "$r" "words=$(col 'steering:alpha#testing-rules-mandatory' 5)"

if [ "$(col 'steering:alpha#testing-rules-mandatory' 6)" = "MANDATORY" ] && [ "$(col 'steering:gamma#ux-rules-non-negotiable' 6)" = "NON-NEGOTIABLE" ]; then r=0; else r=1; fi
check "detects MANDATORY / NON-NEGOTIABLE markers" "$r" "markers: $(col 'steering:alpha#testing-rules-mandatory' 6) $(col 'steering:gamma#ux-rules-non-negotiable' 6)"

if ! grep -q 'not a heading' "$WORK/out.tsv"; then r=0; else r=1; fi
check "ignores headings inside code fences" "$r" "fenced heading was listed"

if [ -n "$(row 'steering:alpha#notes')" ] && [ -n "$(row 'steering:alpha#notes-2')" ]; then r=0; else r=1; fi
check "duplicate headings in one file get unique ids" "$r" "ids: $(cut -f1 "$WORK/out.tsv" | grep notes | tr '\n' ' ')"

if [ "$(col 'steering:beta#plain-section' 4)" = "none" ] && [ "$(col 'steering:beta#plain-section' 5)" = "3" ]; then r=0; else r=1; fi
check "file without frontmatter reports load=none" "$r" "row: $(row 'steering:beta#plain-section')"

if [ "$(col 'steering:gamma#ux-rules-non-negotiable' 4)" = "fileMatch" ]; then r=0; else r=1; fi
check "fileMatch inclusion is reported" "$r" "load=$(col 'steering:gamma#ux-rules-non-negotiable' 4)"

if ! grep -qP '\tAlpha Rules$' "$WORK/out.tsv"; then r=0; else r=1; fi
check "level-1 titles with no body are not units" "$r" "H1 listed"

if [ "$(col 'steering:delta#part-1-branch-hygiene' 5)" = "3" ] && [ -n "$(row 'steering:delta#sub-rule')" ] && [ -z "$(row 'steering:delta#delta-title')" ]; then r=0; else r=1; fi
check "level-1 sections with body text are units (e.g. 'Part N' rules)" "$r" "rows: $(grep 'steering:delta' "$WORK/out.tsv" | cut -f1,5 | tr '\n' ' ')"

if [ "$(col 'hook:demo-hook' 2)" = "hook" ] && [ "$(col 'hook:demo-hook' 4)" = "agentStop" ] && [ "$(col 'hook:demo-hook' 6)" = "askAgent" ]; then r=0; else r=1; fi
check "hooks list when-type as load and then-type as marker" "$r" "row: $(row 'hook:demo-hook')"

if [ "$(col 'hook:legacy-hook' 4)" = "fileEdit" ] && [ "$(col 'hook:legacy-hook' 6)" = "runCommand" ]; then r=0; else r=1; fi
check "hooks in trigger/action format are read too" "$r" "row: $(row 'hook:legacy-hook')"

if [ "$(col 'hook:json-hook' 2)" = "hook" ] && [ "$(col 'hook:json-hook' 4)" = "Stop" ] && [ "$(col 'hook:json-hook' 6)" = "command" ] && [ "$(col 'hook:json-hook' 3)" = ".kiro/hooks/json-hook.json" ]; then r=0; else r=1; fi
check "BUG-004: Kiro V3 .json hooks are listed (trigger as load, action type as marker)" "$r" "row: $(row 'hook:json-hook')"

if [ "$(col 'prompt:review-demo' 2)" = "prompt" ] && [ "$(col 'skill:demo-skill' 2)" = "skill" ]; then r=0; else r=1; fi
check "review prompts and skills are listed" "$r" "prompt=$(row 'prompt:review-demo') skill=$(row 'skill:demo-skill')"

# --check: a classification file covering every id passes.
{ printf 'id\tlayer\tmodule\ttrigger\tmandatory\tnotes\n'; tail -n +2 "$WORK/out.tsv" | cut -f1 | sed 's/$/\tL4\tx\tx\tno\t/'; } > "$WORK/full.tsv"
bash "$SCRIPT" --check "$WORK/full.tsv" "$FIXTURE" > "$WORK/check.txt" 2>&1
r=$?; check "--check passes when every unit is classified" "$r" "$(cat "$WORK/check.txt")"

# --check: a missing id fails and is named.
grep -v '^hook:demo-hook' "$WORK/full.tsv" > "$WORK/missing.tsv"
bash "$SCRIPT" --check "$WORK/missing.tsv" "$FIXTURE" > "$WORK/check.txt" 2>&1
CRC=$?
if [ "$CRC" -ne 0 ] && grep -q 'UNMAPPED.*hook:demo-hook' "$WORK/check.txt"; then r=0; else r=1; fi
check "--check fails and names an unmapped unit" "$r" "rc=$CRC $(cat "$WORK/check.txt")"

# --check: a stale id (no longer in the source) fails and is named.
{ cat "$WORK/full.tsv"; printf 'steering:alpha#gone\tL4\tx\tx\tno\t\n'; } > "$WORK/stale.tsv"
bash "$SCRIPT" --check "$WORK/stale.tsv" "$FIXTURE" > "$WORK/check.txt" 2>&1
CRC=$?
if [ "$CRC" -ne 0 ] && grep -q 'STALE.*steering:alpha#gone' "$WORK/check.txt"; then r=0; else r=1; fi
check "--check fails and names a stale entry" "$r" "rc=$CRC $(cat "$WORK/check.txt")"

# --check: a row with an invalid layer fails.
sed '2s/\tL4\t/\tL9\t/' "$WORK/full.tsv" > "$WORK/badlayer.tsv"
bash "$SCRIPT" --check "$WORK/badlayer.tsv" "$FIXTURE" > "$WORK/check.txt" 2>&1
CRC=$?
if [ "$CRC" -ne 0 ] && grep -q 'BAD-LAYER' "$WORK/check.txt"; then r=0; else r=1; fi
check "--check rejects a layer outside L0-L4" "$r" "rc=$CRC $(cat "$WORK/check.txt")"

if bash "$SCRIPT" "$WORK/does-not-exist" > /dev/null 2>&1; then r=1; else r=0; fi
check "missing root directory -> non-zero exit" "$r" "exited 0"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
