#!/usr/bin/env bash
# test_migrate_kiro_hooks.sh - tests for scripts/migrate-kiro-hooks.sh (BUG-004 / task 80).
#
# Why: Kiro CLI V3 ignores `.kiro/hooks/*.kiro.hook` (when/then) files and reads
# `.kiro/hooks/<id>.json` ({"version":"v1","hooks":[{name, trigger, matcher, action}]}).
# The converter turns each old file into the new schema. These tests pin the
# mapping verified against kiro-cli 3.10.2 on 2026-12-12: trigger names, glob ->
# regex matchers (matched against absolute file paths), the shell-tool matcher,
# `file_path` read from stdin instead of `${filePath}`, the `beforeCommit`
# emulation, and the hook-level `timeout` / `enabled` fields. Generated commands
# are executed with real event JSON, not just inspected.
#
# Usage: bash tests/unit/test_migrate_kiro_hooks.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/migrate-kiro-hooks.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-migrate-hooks.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

# Workspace that looks like an installed project: hooks dir + the stdin helper.
P="$WORK/proj"; H="$P/.kiro/hooks"
mkdir -p "$H" "$P/scripts/lib"
cp "$ROOT/scripts/lib/hook-input.sh" "$P/scripts/lib/"

cat > "$H/lint-py.kiro.hook" <<'EOF'
{"enabled": true, "name": "Lint Python", "description": "lint on save", "version": "1.0.0",
 "when": {"type": "fileEdited", "patterns": ["**/*.py"]},
 "then": {"type": "runCommand", "command": "echo \"got:${filePath}\"", "timeout": 15}}
EOF
cat > "$H/prompt-cmd.kiro.hook" <<'EOF'
{"enabled": true, "name": "Prompt Cmd", "when": {"type": "userPromptSubmit"},
 "then": {"type": "runCommand", "command": "echo prompt-ran", "timeout": 5}}
EOF
cat > "$H/shell-review.kiro.hook" <<'EOF'
{"enabled": false, "name": "Shell Review", "when": {"type": "preToolUse", "toolTypes": ["shell"]},
 "then": {"type": "askAgent", "prompt": "Review the shell command."}}
EOF
cat > "$H/pre-commit.kiro.hook" <<'EOF'
{"enabled": true, "name": "Pre Commit", "when": {"type": "beforeCommit"},
 "then": {"type": "runCommand", "command": "echo COMMIT-CHECK-RAN"}}
EOF
cat > "$H/on-stop.kiro.hook" <<'EOF'
{"enabled": true, "name": "On Stop", "when": {"type": "agentStop"}, "then": {"type": "runCommand", "command": "echo stop"}}
EOF
cat > "$H/task.kiro.hook" <<'EOF'
{"enabled": true, "name": "Task", "when": {"type": "preTaskExecution"}, "then": {"type": "askAgent", "prompt": "Check UX."}}
EOF
cat > "$H/scribe.kiro.hook" <<'EOF'
{"name": "scribe", "version": "0.1.0", "trigger": {"type": "fileEdit", "filePattern": "**/*.{py,ts}"},
 "action": {"type": "runCommand", "command": "echo scribe \"${filePath}\""}}
EOF
cat > "$H/bugs.kiro.hook" <<'EOF'
{"enabled": true, "name": "Bugs", "when": {"type": "fileEdited", "patterns": ["docs/bugs/BUG-*.md", ".kiro/steering/*.md"]},
 "then": {"type": "askAgent", "prompt": "Check the bug doc."}}
EOF

echo "test_migrate_kiro_hooks.sh - script: $SCRIPT"
OUT="$(cd "$P" && bash "$SCRIPT" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ "$(find "$H" -name '*.json' | wc -l)" = 8 ]; then r=0; else r=1; fi
check "converts every .kiro.hook into a .json file" "$r" "rc=$RC out=$OUT"

# jget FILE FILTER - read one value from the single hook entry.
jget() { jq -r ".hooks[0]$2" "$H/$1.json" 2>/dev/null; }

ALL=0
for f in "$H"/*.json; do
  jq -e '.version == "v1" and (.hooks | length) == 1 and (.hooks[0] | (.name|length>0) and (.trigger|length>0) and (.action.type == "command" or .action.type == "agent"))' "$f" >/dev/null 2>&1 || { ALL=1; echo "    bad schema: $f"; }
done
check "every output matches the v1 schema (version, one hook, name, trigger, action)" "$ALL" "see above"

if [ "$(jget lint-py .trigger)" = "PostFileSave" ] && [ "$(jget lint-py .timeout)" = "15" ] && [ "$(jget lint-py .description)" = "lint on save" ]; then r=0; else r=1; fi
check "BUG-004: fileEdited -> PostFileSave; timeout and description kept at hook level" "$r" "$(jq -c '.hooks[0]' "$H/lint-py.json")"

RE="$(jget lint-py .matcher)"
if printf '/w/src/app.py\n' | grep -qE "$RE" && printf 'app.py\n' | grep -qE "$RE" && ! printf '/w/app.pyc\n' | grep -qE "$RE"; then r=0; else r=1; fi
check "BUG-004: glob **/*.py becomes a regex matching absolute paths" "$r" "matcher=$RE"

RE="$(jget bugs .matcher)"
if printf '/w/docs/bugs/BUG-001-x.md\n' | grep -qE "$RE" && printf '/w/.kiro/steering/a.md\n' | grep -qE "$RE" \
   && ! printf '/w/docs/bugs/sub/BUG-1.md\n' | grep -qE "$RE" && ! printf '/w/xdocs/bugs/BUG-1.md\n' | grep -qE "$RE" \
   && ! printf '/w/akiro/steering/a.md\n' | grep -qE "$RE"; then r=0; else r=1; fi
check "multiple globs: anchored at a path boundary, dots escaped, * stays inside one folder" "$r" "matcher=$RE"

RE="$(jget scribe .matcher)"
if [ "$(jget scribe .trigger)" = "PostFileSave" ] && printf '/w/a/b.ts\n' | grep -qE "$RE" && ! printf '/w/a/b.js\n' | grep -qE "$RE"; then r=0; else r=1; fi
check "BUG-004: trigger/action shape with fileEdit and {py,ts} braces converts" "$r" "$(jq -c '.hooks[0]' "$H/scribe.json")"

GOT="$(cd "$P" && printf '%s' '{"hook_event_name":"PostFileSave","file_path":"/w/src/app.py"}' | bash -c "$(jget lint-py .action.command)" 2>&1)"
if [ "$GOT" = "got:/w/src/app.py" ]; then r=0; else r=1; fi
check "BUG-004: generated command receives the file path from stdin JSON" "$r" "got=$GOT"

if [ "$(jget shell-review .trigger)" = "PreToolUse" ] && printf 'execute_bash\n' | grep -qE "$(jget shell-review .matcher)" \
   && [ "$(jget shell-review .action.type)" = "agent" ] && [ "$(jget shell-review .action.prompt)" = "Review the shell command." ] \
   && [ "$(jget shell-review .enabled)" = "false" ]; then r=0; else r=1; fi
check "preToolUse shell + askAgent -> PreToolUse, shell matcher, agent action; enabled:false kept" "$r" "$(jq -c '.hooks[0]' "$H/shell-review.json")"

CMD="$(jget pre-commit .action.command)"
A="$(cd "$P" && printf '%s' '{"tool_name":"execute_bash","tool_input":{"command":"git commit -m x"}}' | bash -c "$CMD" 2>&1)"
B="$(cd "$P" && printf '%s' '{"tool_name":"execute_bash","tool_input":{"command":"ls -la"}}' | bash -c "$CMD" 2>&1)"
if [ "$(jget pre-commit .trigger)" = "PreToolUse" ] && [ "$A" = "COMMIT-CHECK-RAN" ] && [ "$B" = "OK" ]; then r=0; else r=1; fi
check "BUG-004: beforeCommit -> PreToolUse on shell, runs only for git commit" "$r" "commit=$A other=$B"

if [ "$(jget on-stop .trigger)" = "Stop" ] && [ "$(jget task .trigger)" = "PreTaskExec" ] && [ "$(jget prompt-cmd .trigger)" = "UserPromptSubmit" ]; then r=0; else r=1; fi
check "agentStop -> Stop, preTaskExecution -> PreTaskExec, userPromptSubmit -> UserPromptSubmit" "$r" "stop=$(jget on-stop .trigger) task=$(jget task .trigger)"

BEFORE="$(md5sum < "$H/lint-py.json")"
OUT="$(cd "$P" && bash "$SCRIPT" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ "$(md5sum < "$H/lint-py.json")" = "$BEFORE" ] && printf '%s' "$OUT" | grep -q 'skip'; then r=0; else r=1; fi
check "existing .json files are not overwritten without --force" "$r" "rc=$RC out=$OUT"

Q="$WORK/bad"; mkdir -p "$Q/.kiro/hooks"
printf '{"name":"x","when":{"type":"somethingNew"},"then":{"type":"runCommand","command":"true"}}' > "$Q/.kiro/hooks/x.kiro.hook"
OUT="$(cd "$Q" && bash "$SCRIPT" 2>&1)"; RC=$?
if [ "$RC" != 0 ] && printf '%s' "$OUT" | grep -q 'x.kiro.hook' && [ ! -e "$Q/.kiro/hooks/x.json" ]; then r=0; else r=1; fi
check "unknown event type -> non-zero exit, names the file, writes nothing for it" "$r" "rc=$RC out=$OUT"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
