#!/usr/bin/env bash
# test_export_to_claude_hooks.sh - BUG-004 / task 80: export-to-claude.sh reads the
# Kiro V3 hook files (.kiro/hooks/*.json) and translates them into .claude/settings.json.
#
# Why: hooks moved from `.kiro.hook` (when/then) to `.json` ({version:"v1", hooks:[...]})
# because Kiro CLI V3 ignores the old files. The Claude exporter must read the new
# source. It also fixes two old Claude-side defects: hooks that used `${filePath}`
# ran with an empty path (Claude never substitutes it), and file hooks fired on
# every edit regardless of their file pattern. The generated commands are executed
# with Claude-shaped stdin (tool_input.file_path / tool_input.command).
#
# Usage: bash tests/unit/test_export_to_claude_hooks.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-export-claude-hooks.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

P="$WORK/proj"
mkdir -p "$P/scripts/lib" "$P/.kiro"
cp -r "$ROOT/.kiro/steering" "$ROOT/.kiro/agents" "$ROOT/.kiro/prompts" "$ROOT/.kiro/skills" "$P/.kiro/"
cp "$ROOT/scripts/export-to-claude.sh" "$P/scripts/"
cp "$ROOT/scripts/lib/hook-input.sh" "$P/scripts/lib/"
H="$P/.kiro/hooks"; mkdir -p "$H"
(cd "$P" && git init -q)

cat > "$H/py-check.json" <<'EOF'
{"version":"v1","hooks":[{"name":"py check","trigger":"PostFileSave","matcher":"((^|/)(.*/)?[^/]*\\.py$)",
 "action":{"type":"command","command":"KR_FILE=\"$(bash scripts/lib/hook-input.sh file_path)\"; echo \"checked:${KR_FILE}\""}}]}
EOF
cat > "$H/ask-on-prompt.json" <<'EOF'
{"version":"v1","hooks":[{"name":"ask","trigger":"UserPromptSubmit","action":{"type":"agent","prompt":"Remember the rules."}}]}
EOF
cat > "$H/stop-cmd.json" <<'EOF'
{"version":"v1","hooks":[{"name":"stop","trigger":"Stop","action":{"type":"command","command":"echo stopped"}}]}
EOF
cat > "$H/commit-gate.json" <<'EOF'
{"version":"v1","hooks":[{"name":"commit gate","trigger":"PreToolUse","matcher":"^(execute_bash|execute_pwsh)$",
 "action":{"type":"command","command":"KR_CMD=\"$(bash scripts/lib/hook-input.sh tool_command)\"; case \"$KR_CMD\" in *'git commit'*) echo GATE ;; *) echo OK ;; esac"}}]}
EOF
cat > "$H/off.json" <<'EOF'
{"version":"v1","hooks":[{"name":"off","trigger":"Stop","enabled":false,"action":{"type":"command","command":"echo SHOULD-NOT-EXPORT"}}]}
EOF
printf '{"enabled":true,"name":"old","when":{"type":"agentStop"},"then":{"type":"runCommand","command":"echo LEGACY"}}' > "$H/old.kiro.hook"

echo "test_export_to_claude_hooks.sh - exporter: $ROOT/scripts/export-to-claude.sh"
OUT="$(cd "$P" && bash scripts/export-to-claude.sh 2>&1)"; RC=$?
S="$P/.claude/settings.json"
if [ "$RC" = 0 ] && jq empty "$S" 2>/dev/null; then r=0; else r=1; fi
check "exporter runs and writes valid settings.json" "$r" "rc=$RC out=$(printf '%s' "$OUT" | tail -5 | tr '\n' '|')"

# cmd_for EVENT PATTERN - the first generated command under EVENT containing PATTERN.
cmd_for() { jq -r --arg e "$1" --arg p "$2" '.hooks[$e][]?.hooks[]?.command | select(contains($p))' "$S" | head -1; }

C="$(cmd_for PostToolUse 'checked:')"
A="$(cd "$P" && printf '%s' '{"tool_name":"Edit","tool_input":{"file_path":"/w/src/app.py"}}' | bash -c "$C" 2>&1)"
B="$(cd "$P" && printf '%s' '{"tool_name":"Edit","tool_input":{"file_path":"/w/src/app.ts"}}' | bash -c "$C" 2>&1)"
if [ -n "$C" ] && [ "$A" = "checked:/w/src/app.py" ] && [ "$B" = "OK" ]; then r=0; else r=1; fi
check "BUG-004: PostFileSave -> PostToolUse; gets the file path and honours the matcher" "$r" "cmd=$C py=$A ts=$B"

C="$(cmd_for UserPromptSubmit 'ask-on-prompt')"
if [ -n "$C" ] && [ "$(cat "$P/.claude/hooks/prompts/ask-on-prompt.txt" 2>/dev/null)" = "Remember the rules." ]; then r=0; else r=1; fi
check "agent action -> prompt file printed on UserPromptSubmit" "$r" "cmd=$C"

if [ "$(cmd_for Stop 'echo stopped')" = "echo stopped" ]; then r=0; else r=1; fi
check "Stop -> Stop" "$r" "$(jq -c '.hooks.Stop' "$S")"

C="$(jq -r '.hooks.PreToolUse[] | select(.matcher=="Bash") | .hooks[].command | select(contains("KR_CMD"))' "$S" | head -1)"
G="$(cd "$P" && printf '%s' '{"tool_name":"Bash","tool_input":{"command":"git commit -m x"}}' | bash -c "$C" 2>&1)"
if [ "$G" = "GATE" ]; then r=0; else r=1; fi
check "PreToolUse on the shell tool -> PreToolUse Bash, runs on Claude's command payload" "$r" "out=$G"

if ! grep -q 'SHOULD-NOT-EXPORT' "$S"; then r=0; else r=1; fi
check "enabled:false hooks are not exported" "$r" "found in settings"

if ! grep -q 'LEGACY' "$S" && printf '%s' "$OUT" | grep -q 'old.kiro.hook'; then r=0; else r=1; fi
check "BUG-004: legacy .kiro.hook files are not exported and are reported" "$r" "out=$(printf '%s' "$OUT" | grep -i legacy | head -2)"

if grep -qF "\`py-check.json\`" "$P/docs/references/kiro-claude-sync-ledger.md" 2>/dev/null; then r=0; else r=1; fi
check "sync ledger names the .json source" "$r" "$(grep -n 'py-check' "$P/docs/references/kiro-claude-sync-ledger.md" 2>/dev/null | head -2)"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
