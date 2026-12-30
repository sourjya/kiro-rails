#!/usr/bin/env bash
# scripts/lib/hook-input.sh - read one field from a hook's JSON event on stdin.
#
# Why (BUG-004 / task 80): Kiro CLI V3 does not substitute `${filePath}` into hook
# commands. It sends the event as JSON on standard input, for example
#   {"hook_event_name":"PostFileSave","cwd":"...","file_path":"/abs/path"}
#   {"hook_event_name":"PreToolUse","tool_name":"execute_bash","tool_input":{"command":"..."}}
# Claude Code sends `tool_input.file_path` / `tool_input.command`. Hook commands in
# .kiro/hooks/*.json (and their Claude export) call this helper so one command
# works under both agents.
#
# Usage:
#   FILE=$(bash scripts/lib/hook-input.sh file_path)      # Kiro file_path or Claude tool_input.file_path
#   CMD=$(bash scripts/lib/hook-input.sh tool_command)    # tool_input.command
#
# Behaviour: prints the value (empty when absent or when stdin is not JSON) and
# exits 0, so a malformed event never breaks the agent's turn. Exit 2 only for an
# unknown field name. Uses jq when present, otherwise python3; exits 3 if neither
# exists (reported on stderr).
set -uo pipefail

FIELD="${1:-}"
case "$FIELD" in
  file_path)    JQ_EXPR='.file_path // .tool_input.file_path // empty' ;;
  tool_command) JQ_EXPR='.tool_input.command // empty' ;;
  *) echo "usage: hook-input.sh file_path|tool_command  (reads hook event JSON on stdin)" >&2; exit 2 ;;
esac

INPUT="$(cat)"

if command -v jq >/dev/null 2>&1; then
  printf '%s' "$INPUT" | jq -r "$JQ_EXPR" 2>/dev/null || true
  exit 0
fi

if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$INPUT" | python3 -c '
import json, sys
field = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
tool_input = data.get("tool_input") or {}
if field == "file_path":
    value = data.get("file_path") or tool_input.get("file_path")
else:
    value = tool_input.get("command")
if value:
    print(value)
' "$FIELD"
  exit 0
fi

echo "hook-input.sh: needs jq or python3 to read the hook event" >&2
exit 3
