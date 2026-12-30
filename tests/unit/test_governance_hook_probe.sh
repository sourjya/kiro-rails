#!/usr/bin/env bash
# test_governance_hook_probe.sh - tests for scripts/governance-hook-probe.sh (task 81, layer L1).
#
# Why this exists: the hook probe runs ONE real agent session in a COPY of a
# project, with every command hook wrapped so it appends its name to a trace file
# before running. It then reports which hooks fired. Real sessions cost money, so
# the runner is tested here against a FAKE kiro-cli that runs the command hooks
# of the triggers listed in $FAKE_FIRE (like the real engine would) and logs its
# arguments. No model is ever called by this suite.
#
# Usage: bash tests/unit/test_governance_hook_probe.sh
# Exit:  0 if every test passes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RUNNER="$ROOT/scripts/governance-hook-probe.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-gov-hook.XXXXXX")"
PASSED=0
FAILED=0

# Remove only the temp tree this run created.
cleanup() { [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf -- "$WORK"; }
trap cleanup EXIT

# ──────────────────────────────────────────────
# Fixtures
# ──────────────────────────────────────────────

# make_env NAME: fake kiro-cli on PATH plus a project with four hooks.
make_env() {
  local d="$WORK/$1"
  mkdir -p "$d/bin" "$d/project/.kiro/hooks" "$d/out"
  : >"$d/calls.log"
  cat >"$d/bin/kiro-cli" <<EOF
#!/usr/bin/env bash
# fake kiro-cli: log args, then run command hooks of the triggers in \$FAKE_FIRE.
printf '%s\n' "kiro-cli \$*" >> "$d/calls.log"
[ "\${FAKE_EXIT:-0}" -ne 0 ] && exit "\$FAKE_EXIT"
for f in .kiro/hooks/*.json; do
  # Agent hooks: the real engine injects the prompt and the agent runs its "RUN: " line.
  jq -r '.hooks[] | [.trigger, (if .action.type=="command" then .action.command else ((.action.prompt // "") | split("\n") | map(select(startswith("RUN: "))) | (.[0] // "") | sub("^RUN: "; "")) end)] | @tsv' "\$f" |
  while IFS=\$'\t' read -r trig cmd; do
    case " \${FAKE_FIRE:-} " in *" \$trig "*) bash -c "\$cmd" </dev/null >/dev/null 2>&1 ;; esac
  done
done
echo OK
EOF
  chmod +x "$d/bin/kiro-cli"
  mk_hook "$d/project" a "Alpha Prompt" UserPromptSubmit command "true"
  mk_hook "$d/project" b "Bravo Stop" Stop command "true"
  mk_hook "$d/project" c "Charlie Save" PostFileSave command "true"
  mk_hook "$d/project" d "Delta Agent" PreToolUse agent "say hi"
  echo "$d"
}

# mk_hook PROJECT FILE NAME TRIGGER TYPE BODY: writes one hook JSON file.
mk_hook() {
  local key; if [ "$5" = command ]; then key="command"; else key="prompt"; fi
  jq -n --arg n "$3" --arg t "$4" --arg ty "$5" --arg k "$key" --arg b "$6" \
    '{version:"v1",hooks:[{name:$n,trigger:$t,action:({type:$ty} + {($k):$b})}]}' >"$1/.kiro/hooks/$2.json"
}

run_runner() {
  local d="$1"; shift
  OUT="$(PATH="$d/bin:$PATH" KR_LEDGER="$d/ledger.tsv" "$RUNNER" --project "$d/project" --out "$d/out" "$@" 2>&1)"
  RC=$?
}
check() {
  local name="$1"; shift
  if "$@"; then PASSED=$((PASSED + 1)); echo "ok   - $name"
  else FAILED=$((FAILED + 1)); echo "FAIL - $name"; echo "       output: ${OUT:-}" | head -8; fi
}
contains() { printf '%s' "$1" | grep -qE -- "$2"; }
calls() { wc -l <"$1/calls.log" | tr -d ' '; }

# ──────────────────────────────────────────────
# Tests
# ──────────────────────────────────────────────

E=$(make_env fired)
FAKE_FIRE="UserPromptSubmit Stop" run_runner "$E"
check "session ran, exit 0" bash -c '[ "$1" -eq 0 ]' _ "$RC"
check "fired hooks reported FIRED" bash -c 'printf "%s" "$1" | grep -E "Alpha Prompt.*FIRED" | grep -qv NOT_FIRED && printf "%s" "$1" | grep -E "Bravo Stop.*FIRED" | grep -qv NOT_FIRED' _ "$OUT"
check "unfired command hook reported NOT_FIRED" contains "$OUT" "Charlie Save.*NOT_FIRED"
check "agent hook that did not fire reported NOT_FIRED" contains "$OUT" "Delta Agent.*NOT_FIRED"
check "summary counts printed" contains "$OUT" "fired=2 not_fired=2 untraced=0"

E=$(make_env agentfired)
FAKE_FIRE="PreToolUse" run_runner "$E"
check "agent hook traced through its injected shell line -> FIRED" bash -c 'printf "%s" "$1" | grep -E "Delta Agent.*FIRED" | grep -qv NOT_FIRED' _ "$OUT"
check "agent hook original prompt is replaced in the copy" bash -c '! grep -q "say hi" "$(ls -d "$1"/out/*/project | head -1)/.kiro/hooks/d.json"' _ "$E"

E=$(make_env original)
FAKE_FIRE="UserPromptSubmit" run_runner "$E"
check "original project hooks are not modified" bash -c '[ "$(jq -r ".hooks[0].action.command" "$1/project/.kiro/hooks/a.json")" = "true" ]' _ "$E"

E=$(make_env flags)
FAKE_FIRE="Stop" run_runner "$E" --model qwen3-coder-next
check "narrow tool trust, never trust-all" bash -c 'grep -q -- "--trust-tools=fs_write,execute_bash" "$1/calls.log" && ! grep -q -- "--trust-all-tools" "$1/calls.log" && ! grep -q -- " -a " "$1/calls.log"' _ "$E"
check "model passed, non-interactive" bash -c 'grep -q -- "--model qwen3-coder-next" "$1/calls.log" && grep -q -- "--no-interactive" "$1/calls.log"' _ "$E"
check "exactly one session" bash -c '[ "$1" -eq 1 ]' _ "$(calls "$E")"
check "ledger gets one line" bash -c '[ "$(wc -l <"$1/ledger.tsv" | tr -d " ")" -eq 1 ]' _ "$E"

E=$(make_env dry)
run_runner "$E" --dry-run
check "--dry-run calls no CLI, no ledger" bash -c '[ "$1" -eq 0 ] && [ ! -s "$2/ledger.tsv" ]' _ "$(calls "$E")" "$E"

E=$(make_env cap)
printf 'HOOKS\tkiro\t2026-12-12T00:00:00Z\n' >"$E/ledger.tsv"
run_runner "$E" --max-runs 1
check "cap reached -> exit 2, no CLI call" bash -c '[ "$1" -eq 2 ] && [ "$2" -eq 0 ]' _ "$RC" "$(calls "$E")"

E=$(make_env clierr)
FAKE_EXIT=3 run_runner "$E"
check "CLI failure -> exit 1, no fake success" bash -c '[ "$1" -eq 1 ]' _ "$RC"

E=$(make_env noproj)
OUT="$(PATH="$E/bin:$PATH" KR_LEDGER="$E/ledger.tsv" "$RUNNER" --project "$E/none" --out "$E/out" 2>&1)"; RC=$?
check "missing project -> exit 2" bash -c '[ "$1" -eq 2 ]' _ "$RC"

E=$(make_env nohooks)
rm -f "$E"/project/.kiro/hooks/*.json
run_runner "$E"
check "project with no hooks -> exit 2, no CLI call" bash -c '[ "$1" -eq 2 ] && [ "$2" -eq 0 ]' _ "$RC" "$(calls "$E")"

echo
echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
