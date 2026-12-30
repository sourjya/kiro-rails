#!/usr/bin/env bash
# test_hook_input.sh - tests for scripts/lib/hook-input.sh (BUG-004 / task 80).
#
# Why: Kiro CLI V3 no longer substitutes `${filePath}` into hook commands; it sends
# the event as JSON on standard input (`file_path` for file triggers,
# `tool_input.command` for shell tools). Claude Code sends `tool_input.file_path`
# and `tool_input.command`. Hook commands call this helper to read either shape.
# Payload shapes below are copied from the live Kiro probe (2026-12-12) and the
# Claude hook docs.
#
# Usage: bash tests/unit/test_hook_input.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HELPER="$ROOT/scripts/lib/hook-input.sh"
PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

KIRO_FILE='{"hook_event_name":"PostFileSave","cwd":"/w","file_path":"/w/src/app.py"}'
KIRO_SHELL='{"hook_event_name":"PreToolUse","cwd":"/w","tool_name":"execute_bash","tool_input":{"command":"git commit -m \"x\"","cwd":null}}'
CLAUDE_EDIT='{"hook_event_name":"PostToolUse","tool_name":"Edit","tool_input":{"file_path":"/w/src/b.ts","old_string":"a"}}'

echo "test_hook_input.sh - helper: $HELPER"

OUT="$(printf '%s' "$KIRO_FILE" | bash "$HELPER" file_path 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ "$OUT" = "/w/src/app.py" ]; then r=0; else r=1; fi
check "BUG-004: reads Kiro file_path from stdin" "$r" "rc=$RC out=$OUT"

OUT="$(printf '%s' "$CLAUDE_EDIT" | bash "$HELPER" file_path 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ "$OUT" = "/w/src/b.ts" ]; then r=0; else r=1; fi
check "BUG-004: reads Claude tool_input.file_path from stdin" "$r" "rc=$RC out=$OUT"

OUT="$(printf '%s' "$KIRO_SHELL" | bash "$HELPER" tool_command 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ "$OUT" = 'git commit -m "x"' ]; then r=0; else r=1; fi
check "BUG-004: reads tool_input.command (Kiro and Claude share this field)" "$r" "rc=$RC out=$OUT"

OUT="$(printf '%s' "$KIRO_SHELL" | bash "$HELPER" file_path 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then r=0; else r=1; fi
check "missing field -> empty output, exit 0" "$r" "rc=$RC out=$OUT"

OUT="$(printf 'not json' | bash "$HELPER" file_path 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then r=0; else r=1; fi
check "invalid JSON -> empty output, exit 0 (a hook must not crash the agent)" "$r" "rc=$RC out=$OUT"

OUT="$(printf '%s' "$KIRO_FILE" | bash "$HELPER" bogus 2>&1)"; RC=$?
if [ "$RC" = 2 ]; then r=0; else r=1; fi
check "unknown field name -> exit 2 with usage" "$r" "rc=$RC out=$OUT"

# Works without jq (python3 fallback): hide jq from PATH.
NOJQ="$(mktemp -d "${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}/nojq.XXXXXX")"
for b in bash cat python3 env; do p="$(command -v "$b")" && ln -s "$p" "$NOJQ/$b"; done
OUT="$(printf '%s' "$KIRO_FILE" | PATH="$NOJQ" "$NOJQ/bash" "$HELPER" file_path 2>&1)"; RC=$?
rm -rf -- "$NOJQ"
if [ "$RC" = 0 ] && [ "$OUT" = "/w/src/app.py" ]; then r=0; else r=1; fi
check "works without jq (python3 fallback)" "$r" "rc=$RC out=$OUT"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
