#!/usr/bin/env bash
# test_export_to_tools.sh - regression tests for BUG-003 / task 78 (Codex AGENTS.md).
#
# Why: `export-to-tools.sh --codex` concatenated all 22 steering files
# alphabetically into AGENTS.md (~121 KB). Codex loads at most
# `project_doc_max_bytes` (default 32768) of project instructions and truncates
# the rest (openai/codex core/src/agents_md.rs), so testing-standards, session
# isolation and git discipline never reached Codex.
#
# Interim fix pinned here (the full fix is the compact projection, task 67):
#   - a rule index listing every steering file sits inside the byte limit;
#   - core files come first (overrides, agent-boundaries, testing-standards,
#     session-isolation);
#   - manual and fileMatch files are listed in the index, not in the body;
#   - the exporter warns, naming cut-off files, when the output exceeds the limit;
#   - the limit is configurable via CODEX_PROJECT_DOC_MAX_BYTES.
#
# Runs the real exporter against a copy of this repo's .kiro/ in a temp dir.
# Usage: bash tests/unit/test_export_to_tools.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-export-to-tools.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT
LIMIT=32768

PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

# export_codex DIR [ENV...] - copy .kiro + exporter into DIR, run --codex there.
export_codex() {
  local dir="$1"; shift
  mkdir -p "$dir/scripts"
  cp -r "$ROOT/.kiro" "$dir/"
  cp "$ROOT/scripts/export-to-tools.sh" "$dir/scripts/"
  (cd "$dir" && env "$@" bash scripts/export-to-tools.sh --codex > "$dir/out.txt" 2>&1)
  echo $? > "$dir/rc.txt"
}

# offset_of DIR TEXT - byte offset of the first line starting with TEXT (-1 if absent).
offset_of() {
  python3 -I - "$1/AGENTS.md" "$2" <<'EOF'
import sys
data = open(sys.argv[1], 'rb').read()
needle = ('\n' + sys.argv[2]).encode()
i = data.find(needle)
print(i + 1 if i >= 0 else -1)
EOF
}

echo "test_export_to_tools.sh - exporter: $ROOT/scripts/export-to-tools.sh"

D="$WORK/default"
export_codex "$D"

# Every steering file path appears inside the first LIMIT bytes.
MISSING=""
for f in "$ROOT"/.kiro/steering/*.md; do
  p=".kiro/steering/$(basename "$f")"
  if ! head -c "$LIMIT" "$D/AGENTS.md" | grep -qF "$p"; then MISSING="$MISSING $p"; fi
done
if [ -z "$MISSING" ]; then r=0; else r=1; fi
check "BUG-003: rule index names every steering file within the Codex byte limit" "$r" "missing:$MISSING"

ALL_OK=0; DETAIL=""
for title in "# Agent Boundaries" "# Testing Standards" "# Session Isolation"; do
  off="$(offset_of "$D" "$title")"
  if [ "$off" -lt 0 ] || [ "$off" -ge "$LIMIT" ]; then ALL_OK=1; DETAIL="$DETAIL $title@$off"; fi
done
check "BUG-003: core files start inside the Codex byte limit" "$ALL_OK" "late or missing:$DETAIL"

if [ "$(offset_of "$D" "# UX Console-Idiom Rubric")" = "-1" ] && [ "$(offset_of "$D" "# Frontend Patterns")" = "-1" ] \
   && grep -qF ".kiro/steering/ux-console-idiom.md" "$D/AGENTS.md" && grep -qF ".kiro/steering/frontend-patterns.md" "$D/AGENTS.md"; then r=0; else r=1; fi
check "BUG-003: manual and fileMatch files are indexed, not inlined" "$r" "ux@$(offset_of "$D" "# UX Console-Idiom Rubric") fe@$(offset_of "$D" "# Frontend Patterns")"

if [ "$(cat "$D/rc.txt")" = "0" ] && grep -q 'WARNING' "$D/out.txt" && grep -q 'git-and-focus-discipline\|cut off' "$D/out.txt"; then r=0; else r=1; fi
check "BUG-003: exporter warns and names what Codex will cut off" "$r" "rc=$(cat "$D/rc.txt") out=$(tr '\n' '|' < "$D/out.txt")"

# Set the limit just inside change-discipline.md, wherever it lands today, so this tests
# partial-cut reporting without depending on how large the steering files are (the
# default 32 KB limit stopped falling inside it when steering grew, task 77).
CD_OFF="$(offset_of "$D" "# Change Discipline")"
P="$WORK/partly"
if [ "$CD_OFF" -gt 0 ]; then export_codex "$P" CODEX_PROJECT_DOC_MAX_BYTES="$((CD_OFF + 200))"; fi
if [ "$CD_OFF" -gt 0 ] && grep -q 'change-discipline.md (partly)' "$P/out.txt"; then r=0; else r=1; fi
check "BUG-003: a file that starts inside but ends beyond the limit is reported as partly cut" "$r" "cd@$CD_OFF out=$(tr '\n' '|' < "$P/out.txt" 2>/dev/null)"

INDEX_LINES="$(grep -cE '^- `\.kiro/steering/' "$D/AGENTS.md")"
if [ "$INDEX_LINES" -ge 20 ] && ! grep -E '^- `\.kiro/steering/' "$D/AGENTS.md" | grep -q '()'; then r=0; else r=1; fi
check "index has no empty description brackets" "$r" "$(grep -E '^- `\.kiro/steering/' "$D/AGENTS.md" | grep '()' | head -2)"

P_OVR="$(offset_of "$D" "# Project Overrides")"; P_AB="$(offset_of "$D" "# Agent Boundaries")"
if [ "$P_OVR" -ge 0 ] && [ "$P_AB" -gt "$P_OVR" ]; then r=0; else r=1; fi
check "project overrides stay the first rule body, before agent-boundaries" "$r" "overrides@$P_OVR boundaries@$P_AB"

D2="$WORK/biglimit"
export_codex "$D2" CODEX_PROJECT_DOC_MAX_BYTES=10000000
if [ "$(cat "$D2/rc.txt")" = "0" ] && ! grep -q 'WARNING' "$D2/out.txt"; then r=0; else r=1; fi
check "no warning when the configured limit is large enough" "$r" "out=$(tr '\n' '|' < "$D2/out.txt")"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
