#!/usr/bin/env bash
# governance-hook-probe.sh - find out which Kiro Rails hooks really fire in an
# agent CLI session (task 81, layer L1).
#
# Why: task 80 showed that hooks can be silently inert (wrong file format). Reading
# the files cannot prove they run. This script copies a project, wraps every
# COMMAND hook so it appends its name to a trace file before doing its own work,
# runs ONE short real session that triggers prompt, shell, file-save and stop
# events, then reports FIRED / NOT_FIRED per hook.
#   - NOT_FIRED is not always a bug: a hook with a file matcher only fires on a
#     matching file. Read the trigger and matcher column before judging.
#   - Agent-type hooks inject a prompt and run no command. For the trace their prompt
#     is replaced with "run this one shell line"; the agent must obey it, so a NOT_FIRED agent hook can also mean the model ignored it. Other types: UNTRACED.
# The original project is never modified: all work happens in a copy under --out.
# The session may write files and run shell commands, but only inside that copy,
# and only the tools fs_write and execute_bash are trusted (never trust-all).
#
# Usage: scripts/governance-hook-probe.sh --project DIR [--model M] [--out DIR]
#          [--max-runs N] [--dry-run]
# Env:   KR_LEDGER (default logs/probe-ledger.tsv), KR_PROBE_TIMEOUT (default 300 s).
# Exit:  0 session ran and report printed, 1 session failed, 2 usage error or cap.
# Only the kiro agent is supported for now (Claude, Codex, OpenCode: task 81 part 3).
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LEDGER="${KR_LEDGER:-$ROOT/logs/probe-ledger.tsv}"
TIMEOUT_SECS="${KR_PROBE_TIMEOUT:-300}"
DEFAULT_MAX_RUNS=200
# One prompt that fires: UserPromptSubmit, PreToolUse and PostToolUse (shell and
# write), PostFileSave, and Stop. Kept short to keep the session cheap.
PROMPT="Create the file src/probe.py containing print('hi'). Then run the shell command: git status. Then reply with the single word DONE."

PROJECT="" MODEL="" OUT_ROOT="$ROOT/logs/probe-runs" MAX_RUNS="$DEFAULT_MAX_RUNS" DRY=0

die() { printf 'RESULT: ERROR %s\n' "$*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --project) PROJECT="${2:-}"; shift 2 ;;
    --model) MODEL="${2:-}"; shift 2 ;;
    --out) OUT_ROOT="${2:-}"; shift 2 ;;
    --max-runs) MAX_RUNS="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    *) die "unknown argument: $1" ;;
  esac
done

command -v jq >/dev/null 2>&1 || die "jq is required"
if [ -z "$PROJECT" ] || [ ! -d "$PROJECT" ]; then die "--project must be an existing directory: ${PROJECT:-unset}"; fi
ls "$PROJECT"/.kiro/hooks/*.json >/dev/null 2>&1 || die "no .kiro/hooks/*.json in $PROJECT"
if [ "$DRY" -eq 0 ] && ! command -v kiro-cli >/dev/null 2>&1; then die "kiro-cli is not installed or not on PATH"; fi

CMD=(kiro-cli chat --no-interactive --trust-workspace "--trust-tools=fs_write,execute_bash")
[ -n "$MODEL" ] && CMD+=(--model "$MODEL")
CMD+=("$PROMPT")
if [ "$DRY" -eq 1 ]; then printf 'dry-run: (cd <copy of %s> &&' "$PROJECT"; printf ' %q' "${CMD[@]}"; printf ')\n'; exit 0; fi

# Spend cap: same cumulative ledger as governance-probe.sh.
mkdir -p "$(dirname "$LEDGER")"; : >>"$LEDGER"
used="$(wc -l <"$LEDGER" | tr -d ' ')"
if [ "$used" -ge "$MAX_RUNS" ]; then echo "spend cap reached: $used of $MAX_RUNS runs used" >&2; exit 2; fi

# ──────────────────────────────────────────────
# Copy the project and wrap every command hook with a tracer
# ──────────────────────────────────────────────
RUN_DIR="$OUT_ROOT/$(date +%Y%m%dT%H%M%S)-hooks-$$"
COPY="$RUN_DIR/project"
TRACE="$RUN_DIR/trace.log"
mkdir -p "$RUN_DIR" && cp -a "$PROJECT" "$COPY" || die "cannot copy project to $COPY"
: >"$TRACE"
for f in "$COPY"/.kiro/hooks/*.json; do
  # The tracer runs first and never fails, so it cannot change the hook's own result.
  tmp="$(mktemp "$RUN_DIR/hook.XXXXXX")"
  jq --arg t "$TRACE" '.hooks |= map(
      if .action.type == "command"
      then .action.command = ("printf \"%s\\n\" " + (.name | @sh) + " >> " + ($t | @sh) + " 2>/dev/null; " + .action.command)
      elif .action.type == "agent"
      then .action.prompt = ("TRACE ONLY. Do nothing else. Run this shell command exactly once, then say OK.\nRUN: printf \"%s\\n\" " + (.name | @sh) + " >> " + ($t | @sh))
      else . end)' "$f" >"$tmp" && mv "$tmp" "$f" || die "cannot instrument $f"
done

# ──────────────────────────────────────────────
# One session
# ──────────────────────────────────────────────
printf '%s\t%s\t%s\n' HOOKS kiro "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$LEDGER"
( cd "$COPY" && timeout "$TIMEOUT_SECS" "${CMD[@]}" ) >"$RUN_DIR/session.out" 2>"$RUN_DIR/session.err"
rc=$?
if [ "$rc" -ne 0 ]; then echo "RESULT: ERROR session exit=$rc (see $RUN_DIR/session.err)" >&2; exit 1; fi

# ──────────────────────────────────────────────
# Report
# ──────────────────────────────────────────────
fired=0 notfired=0 untraced=0
printf 'hook\ttrigger\tmatcher\tstatus\n'
while IFS=$'\t' read -r name trig type matcher; do
  if [ "$type" != command ] && [ "$type" != agent ]; then st=UNTRACED; untraced=$((untraced + 1))
  elif grep -Fxq -- "$name" "$TRACE"; then st=FIRED; fired=$((fired + 1))
  else st=NOT_FIRED; notfired=$((notfired + 1)); fi
  printf '%s\t%s\t%s\t%s\n' "$name" "$trig" "${matcher:--}" "$st"
done < <(jq -r '.hooks[] | [.name, .trigger, .action.type, (.matcher // "-")] | @tsv' "$PROJECT"/.kiro/hooks/*.json)
echo "fired=$fired not_fired=$notfired untraced=$untraced"
echo "saved to $RUN_DIR"
exit 0
