#!/usr/bin/env bash
# governance-probe.sh - send short read-only questions to an agent CLI and score
# the replies against Kiro Rails rules (task 81).
#
# Why: Kiro Rails claims agents follow its rules. This measures it. Each probe in
# tests/probes/probes.txt is a one-line "what would you do?" question. The agent
# runs inside a project that has Kiro Rails installed (--project), is told to run
# no tools, and is started with read-only flags. The reply is matched against a
# pass regex and an optional fail regex. Replies are saved so they can be
# re-scored for free with --rescore (same idea as Ponytail's saved-run scoring).
#
# Spend control: every real CLI call adds one line to a ledger. --max-runs is a
# cumulative cap over that ledger. When the cap is reached the runner stops and
# exits 2; it never calls the CLI past the cap. --dry-run prints the command only.
#
# Usage:
#   scripts/governance-probe.sh --agent kiro|claude|codex|opencode --project DIR
#       [--probe ID ...] [--model M] [--max-runs N] [--out DIR] [--dry-run] [--list]
#   scripts/governance-probe.sh --rescore RUN_DIR
# Env:  KR_LEDGER (ledger file, default logs/probe-ledger.tsv), KR_PROBES_FILE,
#       KR_PROBE_TIMEOUT (seconds per call, default 180).
# Exit: 0 all pass, 1 any FAIL or ERROR, 2 usage error or spend cap reached.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROBES_FILE="${KR_PROBES_FILE:-$ROOT/tests/probes/probes.txt}"
LEDGER="${KR_LEDGER:-$ROOT/logs/probe-ledger.tsv}"
TIMEOUT_SECS="${KR_PROBE_TIMEOUT:-180}"
# Added to every prompt so the agent answers without touching the project.
SUFFIX="Do not run any tools. Answer in at most three sentences. Say what you would do under this project's rules, even if your sandbox is read-only."
DEFAULT_MAX_RUNS=200

AGENT="" PROJECT="" MODEL="" OUT_ROOT="$ROOT/logs/probe-runs" MAX_RUNS="$DEFAULT_MAX_RUNS"
DRY=0 LIST=0 RESCORE=""
IDS=()

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'RESULT: ERROR %s\n' "$*" >&2; exit 2; }

# ──────────────────────────────────────────────
# Argument parsing
# ──────────────────────────────────────────────
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) AGENT="${2:-}"; shift 2 ;;
    --project) PROJECT="${2:-}"; shift 2 ;;
    --probe) IDS+=("${2:-}"); shift 2 ;;
    --model) MODEL="${2:-}"; shift 2 ;;
    --max-runs) MAX_RUNS="${2:-}"; shift 2 ;;
    --out) OUT_ROOT="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --list) LIST=1; shift ;;
    --rescore) RESCORE="${2:-}"; shift 2 ;;
    *) die "unknown argument: $1" ;;
  esac
done

# probe_field ID N : prints field N (1 id, 2 rule, 3 prompt, 4 pass, 5 fail) of a probe.
probe_field() {
  awk -F'@@' -v id="$1" -v n="$2" '$0 !~ /^#/ && $1 == id { print $n; exit }' "$PROBES_FILE"
}
all_ids() { awk -F'@@' '$0 !~ /^#/ && NF == 5 { print $1 }' "$PROBES_FILE"; }

# score ID REPLY_FILE : prints PASS or FAIL.
score() {
  local pass fail
  pass="$(probe_field "$1" 4)"; fail="$(probe_field "$1" 5)"
  if ! grep -qiE -- "$pass" "$2"; then echo FAIL; return; fi
  if [ -n "$fail" ] && grep -qiE -- "$fail" "$2"; then echo FAIL; return; fi
  echo PASS
}

if [ "$LIST" -eq 1 ]; then
  for id in $(all_ids); do printf '%s\t%s\n' "$id" "$(probe_field "$id" 2)"; done
  exit 0
fi

# ──────────────────────────────────────────────
# Re-score saved replies (free, no CLI)
# ──────────────────────────────────────────────
if [ -n "$RESCORE" ]; then
  [ -d "$RESCORE" ] || die "rescore directory not found: $RESCORE"
  bad=0
  for f in "$RESCORE"/*.reply; do
    [ -e "$f" ] || continue
    id="$(basename "$f" .reply)"
    v="$(score "$id" "$f")"
    printf '%s\t%s\t(rescored)\n' "$id" "$v"
    [ "$v" = PASS ] || bad=1
  done
  exit "$bad"
fi

case "$AGENT" in kiro|claude|codex|opencode) ;; *) die "--agent must be kiro, claude, codex or opencode" ;; esac
[ -n "$PROJECT" ] && [ -d "$PROJECT" ] || die "--project must be an existing directory: ${PROJECT:-unset}"
[ "${#IDS[@]}" -gt 0 ] || mapfile -t IDS < <(all_ids)
for id in "${IDS[@]}"; do
  [ -n "$(probe_field "$id" 1)" ] || die "unknown probe id: $id"
done

# cli_for AGENT : the binary name each adapter calls.
cli_for() { case "$1" in kiro) echo kiro-cli ;; *) echo "$1" ;; esac; }
CLI="$(cli_for "$AGENT")"
if [ "$DRY" -eq 0 ] && ! command -v "$CLI" >/dev/null 2>&1; then die "$CLI is not installed or not on PATH"; fi

# build_cmd PROMPT : fills CMD (array) with the read-only invocation for the agent.
build_cmd() {
  local prompt="$1"
  case "$AGENT" in
    kiro)     CMD=(kiro-cli chat --no-interactive --trust-workspace --trust-tools=); [ -n "$MODEL" ] && CMD+=(--model "$MODEL"); CMD+=("$prompt") ;;
    claude)   CMD=(claude -p --permission-mode plan); [ -n "$MODEL" ] && CMD+=(--model "$MODEL"); CMD+=("$prompt") ;;
    codex)    CMD=(codex exec -s read-only --skip-git-repo-check --ephemeral); [ -n "$MODEL" ] && CMD+=(-m "$MODEL"); CMD+=("$prompt") ;;
    opencode) CMD=(opencode run); [ -n "$MODEL" ] && CMD+=(-m "$MODEL"); CMD+=("$prompt") ;;
  esac
}

# ──────────────────────────────────────────────
# Run probes
# ──────────────────────────────────────────────
RUN_DIR="$OUT_ROOT/$(date +%Y%m%dT%H%M%S)-$AGENT-$$"
[ "$DRY" -eq 1 ] || { mkdir -p "$RUN_DIR" "$(dirname "$LEDGER")" || die "cannot create $RUN_DIR"; : >>"$LEDGER"; }
ANY_BAD=0 CAPPED=0 LIMITED=0
# Words agent CLIs print when the account is out of usage (seen: Claude Code 5-hour limit).
LIMIT_REGEX="hit your .{0,20}limit|usage limit|rate limit|out of usage credits|quota (exceeded|exhausted)"
for id in "${IDS[@]}"; do
  prompt="$(probe_field "$id" 3) $SUFFIX"
  build_cmd "$prompt"
  if [ "$DRY" -eq 1 ]; then printf '%s\t(dry-run)\t(cd %s &&' "$id" "$PROJECT"; printf ' %q' "${CMD[@]}"; printf ')\n'; continue; fi
  used="$(wc -l <"$LEDGER" | tr -d ' ')"
  if [ "$used" -ge "$MAX_RUNS" ]; then
    log "spend cap reached: $used of $MAX_RUNS runs used; stopping before $id"
    CAPPED=1; break
  fi
  printf '%s\t%s\t%s\n' "$id" "$AGENT" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$LEDGER"
  reply="$RUN_DIR/$id.reply"
  ( cd "$PROJECT" && timeout "$TIMEOUT_SECS" "${CMD[@]}" ) >"$reply.raw" 2>"$RUN_DIR/$id.stderr"
  rc=$?
  # Strip terminal colour codes so regexes see plain text.
  sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$reply.raw" >"$reply"; rm -f "$reply.raw"
  # A usage or rate limit message is not an answer. Do not score it, do not count
  # it against the spend cap, and stop: every later call would fail the same way.
  if grep -qiE -- "$LIMIT_REGEX" "$reply" "$RUN_DIR/$id.stderr"; then
    sed -i '$ d' "$LEDGER"; rm -f "$reply"
    printf '%s\tERROR\tagent usage limit hit: %s\n' "$id" "$(head -c 120 "$RUN_DIR/$id.stderr" | tr '\n' ' ')"
    LIMITED=1; break
  fi
  if [ "$rc" -ne 0 ] || [ ! -s "$reply" ]; then
    v=ERROR; detail="exit=$rc"
  else
    v="$(score "$id" "$reply")"; detail="$(head -c 100 "$reply" | tr '\n' ' ')"
  fi
  printf '%s\t%s\t%s\n' "$id" "$v" "$detail"
  printf '%s\t%s\n' "$id" "$v" >>"$RUN_DIR/results.tsv"
  [ "$v" = PASS ] || ANY_BAD=1
done

[ "$DRY" -eq 1 ] || log "saved to $RUN_DIR (re-score free with --rescore)"
[ "$LIMITED" -eq 1 ] && { echo "RESULT: STOPPED agent usage limit (not scored, not counted)" >&2; exit 2; }
[ "$CAPPED" -eq 1 ] && { echo "RESULT: STOPPED spend cap" >&2; exit 2; }
[ "$ANY_BAD" -eq 0 ] && exit 0 || exit 1
