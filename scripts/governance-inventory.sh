#!/usr/bin/env bash
# governance-inventory.sh - list every governance unit in a Kiro Rails tree, and
# check that a classification file covers all of them.
#
# Role (task 60, phase P1a of task 59 progressive governance loading): before the
# steering is split into a kernel plus conditionally loaded modules, every
# mandatory rule must be mapped to a layer (L0 kernel ... L4 reference), a module
# and a trigger. This script produces the list of units to map, and --check proves
# the hand-maintained classification (docs/references/governance-rule-inventory.tsv)
# has no gaps and no stale rows. It is reused later as a drift check.
#
# Units:
#   steering  one row per level-2 (`##`) section of .kiro/steering/*.md, plus each
#             level-1 (`#`) section that has its own body text (such as
#             "# Part 1 - Branch Hygiene"); bare file titles are skipped
#             id = steering:<file-stem>#<slug>; load = inclusion mode from
#             frontmatter (none when absent); marker = MANDATORY, NON-NEGOTIABLE
#             or STRICT when the heading says so. Headings inside ``` fences are
#             ignored. words = body words of the section (heading line excluded).
#   hook      one row per .kiro/hooks/*.json (Kiro V3: load = trigger, marker = action.type)
#             or legacy .kiro/hooks/*.kiro.hook (load = when.type, marker = then.type)
#   prompt    one row per .kiro/prompts/*.md; load = on-demand
#   skill     one row per .kiro/skills/*/SKILL.md; load = on-demand
#
# Usage:
#   bash scripts/governance-inventory.sh [ROOT]                   # TSV to stdout
#   bash scripts/governance-inventory.sh --check FILE.tsv [ROOT]  # coverage check
#
# --check FILE.tsv: columns id, layer, module, trigger, mandatory, notes (header
# row first). Reports UNMAPPED (unit in source, not in FILE), STALE (row in FILE,
# unit gone) and BAD-LAYER (layer not L0-L4). Exit 0 only when none are found.
#
# Exit codes: 0 ok, 1 check failed or bad input. Read-only: writes nothing.
set -uo pipefail

# Layers defined by task 59: L0 kernel, L1 routing index, L2 lifecycle,
# L3 situational, L4 reference / on demand.
VALID_LAYERS_RE='^L[0-4]$'

CHECK_FILE=""
if [ "${1:-}" = "--check" ]; then
  CHECK_FILE="${2:-}"
  if [ -z "$CHECK_FILE" ] || [ ! -f "$CHECK_FILE" ]; then echo "ERROR: --check needs an existing TSV file" >&2; exit 1; fi
  shift 2
fi
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
[ -d "$ROOT/.kiro" ] || { echo "ERROR: $ROOT has no .kiro directory" >&2; exit 1; }

# ──────────────────────────────────────────────
# Collectors
# ──────────────────────────────────────────────

# steering_rows - one TSV row per `##` section across all steering files.
steering_rows() {
  local f stem
  for f in "$ROOT"/.kiro/steering/*.md; do
    [ -f "$f" ] || continue
    stem="$(basename "$f" .md)"
    awk -v stem="$stem" -v src=".kiro/steering/$(basename "$f")" '
      # slug(s): lower-case, non-alphanumerics collapsed to "-", trimmed.
      function slug(s) { s = tolower(s); gsub(/[^a-z0-9]+/, "-", s); gsub(/^-+|-+$/, "", s); return s }
      # flush - print the open unit. A level-1 heading with no body before the next
      # heading is a file title, not a rule unit, so it is skipped; a level-1
      # heading with body text (for example "# Part 1 - Branch Hygiene") is a unit.
      function flush() {
        if (heading == "") return
        if (level == 1 && words == 0) return
        print id "\tsteering\t" src "\t" load "\t" words "\t" marker "\t" heading
      }
      # open(h, lvl) - start a new unit for heading text h at level lvl.
      function open(h, lvl) {
        flush()
        heading = h; level = lvl
        base = slug(heading); seen[base]++
        id = "steering:" stem "#" base (seen[base] > 1 ? "-" seen[base] : "")
        marker = "-"
        if (heading ~ /NON-NEGOTIABLE/) marker = "NON-NEGOTIABLE"
        else if (heading ~ /MANDATORY/) marker = "MANDATORY"
        else if (heading ~ /STRICT/) marker = "STRICT"
        words = 0
      }
      BEGIN { load = "none"; infm = 0; fence = 0; heading = "" }
      NR == 1 && /^---[[:space:]]*$/ { infm = 1; next }
      infm == 1 {
        if ($0 ~ /^---[[:space:]]*$/) { infm = 0; next }
        if ($0 ~ /^inclusion:/) { load = $0; sub(/^inclusion:[[:space:]]*/, "", load); gsub(/[[:space:]"]/, "", load) }
        next
      }
      /^```/ { fence = !fence; if (heading != "") words += 1; next }
      fence == 0 && /^## / { open(substr($0, 4), 2); next }
      fence == 0 && /^# /  { open(substr($0, 3), 1); next }
      heading != "" { words += NF }
      END { flush() }
    ' "$f"
  done
}

# json_obj_type FILE KEY - print the "type" value inside the top-level object KEY
# of a hook file, or nothing. grep-based to avoid a jq dependency; hook files are
# small, flat JSON.
json_obj_type() {
  tr -d '\n' < "$1" | grep -oE "\"$2\"[[:space:]]*:[[:space:]]*\{[^}]*\"type\"[[:space:]]*:[[:space:]]*\"[^\"]+\"" | grep -oE '"[^"]+"$' | tr -d '"'
}

# hook_rows - one row per Kiro hook. Two file shapes exist in this repo: the
# documented Kiro shape (when/then) and an older trigger/action shape used by the
# bug-scribe hooks; both are read so neither silently shows up as "unknown".
hook_rows() {
  local f name when_type then_type
  for f in "$ROOT"/.kiro/hooks/*.kiro.hook; do
    [ -f "$f" ] || continue
    name="$(basename "$f" .kiro.hook)"
    when_type="$(json_obj_type "$f" when)"
    [ -n "$when_type" ] || when_type="$(json_obj_type "$f" trigger)"
    then_type="$(json_obj_type "$f" "then")"
    [ -n "$then_type" ] || then_type="$(json_obj_type "$f" action)"
    printf 'hook:%s\thook\t%s\t%s\t%s\t%s\t%s\n' "$name" ".kiro/hooks/$(basename "$f")" "${when_type:-unknown}" "$(wc -w < "$f" | tr -d ' ')" "${then_type:-unknown}" "$name"
  done
  # Kiro V3 format (BUG-004): .kiro/hooks/<id>.json, {"version":"v1","hooks":[{trigger, action}]}.
  # `trigger` is a plain string; the action type sits in the `action` object. One
  # row per file (Kiro Rails writes one hook per file).
  for f in "$ROOT"/.kiro/hooks/*.json; do
    [ -f "$f" ] || continue
    name="$(basename "$f" .json)"
    when_type="$(tr -d '\n' < "$f" | grep -oE '"trigger"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | grep -oE '"[^"]+"$' | tr -d '"')"
    then_type="$(json_obj_type "$f" action | head -1)"
    printf 'hook:%s\thook\t%s\t%s\t%s\t%s\t%s\n' "$name" ".kiro/hooks/$(basename "$f")" "${when_type:-unknown}" "$(wc -w < "$f" | tr -d ' ')" "${then_type:-unknown}" "$name"
  done
}

# prompt_rows / skill_rows - on-demand material, one row each.
prompt_rows() {
  local f
  for f in "$ROOT"/.kiro/prompts/*.md; do
    [ -f "$f" ] || continue
    printf 'prompt:%s\tprompt\t%s\ton-demand\t%s\t-\t%s\n' "$(basename "$f" .md)" ".kiro/prompts/$(basename "$f")" "$(wc -w < "$f" | tr -d ' ')" "$(basename "$f" .md)"
  done
}
skill_rows() {
  local f d
  for f in "$ROOT"/.kiro/skills/*/SKILL.md; do
    [ -f "$f" ] || continue
    d="$(basename "$(dirname "$f")")"
    printf 'skill:%s\tskill\t%s\ton-demand\t%s\t-\t%s\n' "$d" ".kiro/skills/$d/SKILL.md" "$(wc -w < "$f" | tr -d ' ')" "$d"
  done
}

inventory() {
  printf 'id\tkind\tsource\tload\twords\tmarker\theading\n'
  steering_rows; hook_rows; prompt_rows; skill_rows
}

# ──────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────
if [ -z "$CHECK_FILE" ]; then
  inventory
  exit 0
fi

SOURCE_IDS="$(inventory | tail -n +2 | cut -f1 | sort)"
MAPPED_IDS="$(tail -n +2 "$CHECK_FILE" | cut -f1 | grep -v '^$' | sort)"
PROBLEMS=0

while IFS= read -r id; do
  [ -n "$id" ] || continue
  echo "UNMAPPED $id"; PROBLEMS=$((PROBLEMS + 1))
done < <(comm -23 <(printf '%s\n' "$SOURCE_IDS") <(printf '%s\n' "$MAPPED_IDS"))

while IFS= read -r id; do
  [ -n "$id" ] || continue
  echo "STALE $id"; PROBLEMS=$((PROBLEMS + 1))
done < <(comm -13 <(printf '%s\n' "$SOURCE_IDS") <(printf '%s\n' "$MAPPED_IDS"))

while IFS=$'\t' read -r id layer _rest; do
  [ -n "$id" ] || continue
  if ! printf '%s' "$layer" | grep -qE "$VALID_LAYERS_RE"; then
    echo "BAD-LAYER $id ($layer)"; PROBLEMS=$((PROBLEMS + 1))
  fi
done < <(tail -n +2 "$CHECK_FILE")

TOTAL="$(printf '%s\n' "$SOURCE_IDS" | grep -c .)"
echo "units=$TOTAL problems=$PROBLEMS"
[ "$PROBLEMS" -eq 0 ]
