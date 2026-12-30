#!/usr/bin/env bash
# test_export_to_claude_steering.sh - task 92 step 1: export-to-claude.sh places each
# steering file by its Kiro inclusion mode instead of concatenating all of them into
# .claude/CLAUDE.md.
#
#   inclusion: always / none  -> .claude/CLAUDE.md            (loads at launch)
#   inclusion: fileMatch      -> .claude/rules/<name>.md      (paths: from fileMatchPattern)
#   inclusion: auto           -> .claude/skills/<name>/SKILL.md (name + description)
#   inclusion: manual         -> .claude/reference/<name>.md  (only when pointed at)
#
# Why: every always-loaded word costs context on every turn. Files Kiro itself loads
# only on a file match, on relevance, or on request should not sit in CLAUDE.md.
#
# Groups (from the task 92 step-1 spec): conservation, file-match, manual+auto,
# fallback, cross-references, full mode, determinism; plus the auto-description
# failure (requirement 3) and check-claude-fresh coverage (requirement 8).
#
# The test runs the exporter in a throwaway copy of this repo's .kiro tree with a
# few fixture steering files added, so it exercises the real steering set too.
#
# Usage: bash tests/unit/test_export_to_claude_steering.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-export-claude-steering.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

# The full-mode test compares against the exporter as it was before task 92.
# shortcut: pinned to the pre-change commit; if a later change alters BOTH modes on
# purpose (hooks, agents), move this pin to that commit.
BASELINE_REV="ed7500a"

PASSED=0
FAILED=0
# check NAME RC DETAIL - record one assertion (RC 0 = pass).
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

# mkproj DIR - a minimal kiro-rails project: real .kiro tree + exporter + fixtures.
mkproj() {
  local p="$1"
  mkdir -p "$p/scripts/lib"
  cp -r "$ROOT/.kiro" "$p/"
  cp "$ROOT/scripts/export-to-claude.sh" "$ROOT/scripts/check-claude-fresh.sh" \
     "$ROOT/scripts/claude-guard-bash.sh" "$p/scripts/"
  cp "$ROOT/scripts/lib/hook-input.sh" "$p/scripts/lib/"
  local s="$p/.kiro/steering"
  cat > "$s/fx-fm-string.md" <<'EOF'
---
inclusion: fileMatch
fileMatchPattern: "**/*.fxs"
---

# FX File Match String

FXSTRING rule body line.
EOF
  cat > "$s/fx-fm-array.md" <<'EOF'
---
inclusion: fileMatch
fileMatchPattern: ["**/*.fxa", "lib/**/*.fxb"]
---

# FX File Match Array

FXARRAY rule body line.
EOF
  cat > "$s/fx-manual.md" <<'EOF'
---
inclusion: manual
---

# FX Manual Reference

FXMANUAL body line.
EOF
  cat > "$s/fx-auto.md" <<'EOF'
---
inclusion: auto
description: FX auto fixture used by the steering export test
---

# FX Auto Skill

FXAUTO body line. See `.kiro/steering/fx-manual.md` and `fx-fm-string.md`.
EOF
  cat > "$s/fx-bad.md" <<'EOF'
---
inclusion: sometimes
---

# FX Bad Mode

FXBAD body line.
EOF
  # A prompt that points at a moved file, so command cross-refs are exercised.
  cat > "$p/.kiro/prompts/fx-prompt.md" <<'EOF'
---
description: FX prompt fixture
---

Load `.kiro/steering/fx-manual.md` and `.kiro/steering/fx-auto.md` first.
EOF
  (cd "$p" && git init -q && git add -A && git -c user.email=t@t -c user.name=t commit -qm fx)
}

# body_of FILE - the file with its leading front matter block removed.
body_of() { awk 'NR==1 && $0=="---" {fm=1; next} fm==1 && $0=="---" {fm=2; next} fm!=1' "$1"; }

echo "test_export_to_claude_steering.sh - exporter: $ROOT/scripts/export-to-claude.sh"

P="$WORK/proj"; mkproj "$P"
ERR="$WORK/export.err"
(cd "$P" && bash scripts/export-to-claude.sh >/dev/null 2>"$ERR"); RC=$?
C="$P/.claude"
check "exporter runs" "$RC" "rc=$RC err=$(tail -5 "$ERR" | tr '\n' '|')"

# ── File-match ──────────────────────────────────────────────────────────────
r=0; grep -q 'FXSTRING' "$C/CLAUDE.md" && r=1
grep -q 'FXSTRING' "$C/rules/fx-fm-string.md" 2>/dev/null || r=1
check "file-match (string): absent from CLAUDE.md, present in rules/" "$r" "placement wrong"
r=0; body_of "$C/rules/fx-fm-string.md" >/dev/null 2>&1 || r=1
awk 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f' "$C/rules/fx-fm-string.md" 2>/dev/null \
  | grep -qx '  - "\*\*/\*\.fxs"' || r=1
check "file-match (string): paths front matter carries the glob" "$r" "$(head -5 "$C/rules/fx-fm-string.md" 2>/dev/null | tr '\n' '|')"
r=0; grep -q 'FXARRAY' "$C/CLAUDE.md" && r=1
fm=$(awk 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f' "$C/rules/fx-fm-array.md" 2>/dev/null)
printf '%s\n' "$fm" | grep -qx '  - "\*\*/\*\.fxa"' || r=1
printf '%s\n' "$fm" | grep -qx '  - "lib/\*\*/\*\.fxb"' || r=1
printf '%s\n' "$fm" | grep -q 'inclusion' && r=1
check "file-match (array): both globs in paths, no Kiro keys left" "$r" "fm=$(printf '%s' "$fm" | tr '\n' '|')"
r=0; for f in frontend-patterns api-contract-discipline; do
  [ -f "$C/rules/$f.md" ] || r=1
  grep -q "^inclusion: fileMatch" "$C/CLAUDE.md" && r=1
done
check "file-match: real frontend-patterns + api-contract-discipline in rules/" "$r" "$(ls "$C/rules" 2>&1 | tr '\n' ' ')"

# ── Manual and auto ─────────────────────────────────────────────────────────
r=0; grep -q 'FXMANUAL' "$C/CLAUDE.md" && r=1
grep -q 'FXMANUAL' "$C/reference/fx-manual.md" 2>/dev/null || r=1
head -1 "$C/reference/fx-manual.md" 2>/dev/null | grep -qx -- '---' && r=1
check "manual: in reference/, absent from CLAUDE.md, no front matter" "$r" "placement wrong"
r=0; grep -q 'FXAUTO' "$C/CLAUDE.md" && r=1
S="$C/skills/fx-auto/SKILL.md"
grep -q 'FXAUTO' "$S" 2>/dev/null || r=1
fm=$(awk 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f' "$S" 2>/dev/null)
printf '%s\n' "$fm" | grep -qx 'name: fx-auto' || r=1
printf '%s\n' "$fm" | grep -qx 'description: "FX auto fixture used by the steering export test"' || r=1
check "auto: skills/<name>/SKILL.md with name + description, absent from CLAUDE.md" "$r" "fm=$(printf '%s' "$fm" | tr '\n' '|')"
r=0; for f in versioning naming-conventions; do [ -f "$C/skills/$f/SKILL.md" ] || r=1; done
for f in ux-console-idiom ux-pattern-registry; do [ -f "$C/reference/$f.md" ] || r=1; done
check "auto/manual: real versioning, naming-conventions, ux-* placed" "$r" "skills=$(ls "$C/skills" | tr '\n' ' ') ref=$(ls "$C/reference" 2>&1 | tr '\n' ' ')"
r=0; for n in frontend-patterns api-contract-discipline versioning naming-conventions ux-console-idiom ux-pattern-registry fx-auto fx-manual fx-fm-string; do
  grep -q "^- \*\*$n\*\*" "$C/CLAUDE.md" || r=1
done
check "index: CLAUDE.md lists every moved file" "$r" "$(grep -n '^- \*\*' "$C/CLAUDE.md" | tail -12 | tr '\n' '|')"
r=0; grep -q '^inclusion:' "$C/CLAUDE.md" && r=1
check "CLAUDE.md carries no Kiro front matter" "$r" "$(grep -n '^inclusion:' "$C/CLAUDE.md" | head -3 | tr '\n' '|')"

# Requirement 3: an auto file with no description stops the export, naming the file.
P2="$WORK/nodesc"; mkproj "$P2"
printf -- '---\ninclusion: auto\n---\n\n# FX No Desc\n\nbody\n' > "$P2/.kiro/steering/fx-nodesc.md"
out=$(cd "$P2" && bash scripts/export-to-claude.sh 2>&1); rc=$?
r=0; [ "$rc" -ne 0 ] || r=1; printf '%s' "$out" | grep -q 'fx-nodesc.md' || r=1
check "auto without description fails, naming the file" "$r" "rc=$rc out=$(printf '%s' "$out" | tail -3 | tr '\n' '|')"

# ── Fallback ────────────────────────────────────────────────────────────────
r=0; grep -q 'FXBAD' "$C/CLAUDE.md" || r=1
grep -q 'fx-bad.md' "$ERR" || r=1
check "fallback: unknown mode lands in CLAUDE.md with a warning" "$r" "err=$(grep -i warn "$ERR" | head -3 | tr '\n' '|')"

# ── Conservation ────────────────────────────────────────────────────────────
# Each steering file's H1 appears in exactly one target, and every body line that
# carries no rewritable reference is present in that target.
targets=("$C/CLAUDE.md")
for f in "$C"/rules/*.md "$C"/reference/*.md; do [ -f "$f" ] && targets+=("$f"); done
for sf in "$P"/.kiro/steering/*.md; do
  n=$(basename "$sf" .md); [ -f "$C/skills/$n/SKILL.md" ] && targets+=("$C/skills/$n/SKILL.md")
done
bad=""
for sf in "$P"/.kiro/steering/*.md; do
  h1=$(grep -m1 '^# ' "$sf")
  hits=(); for t in "${targets[@]}"; do grep -qxF -- "$h1" "$t" && hits+=("$t"); done
  if [ "${#hits[@]}" -ne 1 ]; then bad+=" $(basename "$sf"):hits=${#hits[@]}"; continue; fi
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in *'.md`'*) continue ;; esac
    grep -qxF -- "$line" "${hits[0]}" || { bad+=" $(basename "$sf"):missing-line"; break; }
  done < <(body_of "$sf")
done
r=0; [ -z "$bad" ] || r=1
check "conservation: every steering file in exactly one target, body intact" "$r" "$bad"

# ── Cross-references ────────────────────────────────────────────────────────
refs=$(grep -rhoE '`\.claude/(rules|reference|skills)/[^`]+`' "$C" | tr -d '`' | sort -u)
r=0; missing=""
for ref in $refs; do [ -e "$P/$ref" ] || { r=1; missing+=" $ref"; }; done
[ -n "$refs" ] || { r=1; missing="no rewritten refs found"; }
check "cross-refs: every rewritten reference exists in the output" "$r" "$missing"
r=0; for n in frontend-patterns api-contract-discipline versioning naming-conventions ux-console-idiom ux-pattern-registry fx-manual fx-auto; do
  grep -rq "\`\.kiro/steering/$n\.md\`" "$C" && { r=1; echo "    stale ref to $n" >&2; }
done
check "cross-refs: no backticked .kiro/steering ref to a moved file remains" "$r" "stale refs"
n6=$(grep -rho '`\.claude/reference/ux-console-idiom\.md`' "$C/commands" "$C/CLAUDE.md" | wc -l)
r=0; [ "$n6" -ge 6 ] || r=1
check "cross-refs: six ux-console-idiom refs point at .claude/reference/" "$r" "count=$n6"

# ── Full mode ───────────────────────────────────────────────────────────────
PF="$WORK/full"; PB="$WORK/base"; mkproj "$PF"; mkproj "$PB"
# The baseline exporter predates the public-release scrub, which renamed internal
# ticket ids in the exporter's printed text to "task N". Apply the same rename to the
# baseline so full mode is still checked against the old logic. `[K]` keeps the
# internal prefix itself out of this file.
git -C "$ROOT" show "$BASELINE_REV:scripts/export-to-claude.sh" \
  | sed -E 's/\b[K]RL-([0-9]+)/task \1/g' > "$PB/scripts/export-to-claude.sh"
(cd "$PB" && bash scripts/export-to-claude.sh >/dev/null 2>&1)
(cd "$PF" && KR_CLAUDE_EXPORT=full bash scripts/export-to-claude.sh >/dev/null 2>&1)
r=0; d=$(diff -r "$PB/.claude" "$PF/.claude" 2>&1) || r=1
diff -q "$PB/docs/references/kiro-claude-sync-ledger.md" "$PF/docs/references/kiro-claude-sync-ledger.md" >/dev/null 2>&1 || r=1
check "full mode: byte-identical to the pre-task-92 export" "$r" "$(printf '%s' "$d" | head -5 | tr '\n' '|')"

# ── Determinism ─────────────────────────────────────────────────────────────
(cd "$P" && bash scripts/export-to-claude.sh "$WORK/d1/.claude" >/dev/null 2>&1 \
         && bash scripts/export-to-claude.sh "$WORK/d2/.claude" >/dev/null 2>&1)
r=0; d=$(diff -r "$WORK/d1" "$WORK/d2" 2>&1) || r=1
[ -d "$WORK/d1/.claude/rules" ] || r=1
check "determinism: two runs give identical trees" "$r" "$(printf '%s' "$d" | head -5 | tr '\n' '|')"

# ── check-claude-fresh covers rules/ and reference/ ─────────────────────────
r=0; (cd "$P" && bash scripts/check-claude-fresh.sh >/dev/null 2>&1) || r=1
echo stray > "$C/rules/stray.md"; echo stray > "$C/reference/stray.md"
(cd "$P" && bash scripts/check-claude-fresh.sh >/dev/null 2>&1) && r=1
check "check-claude-fresh: OK when fresh, STALE on stray rules/reference file" "$r" "fresh check wrong"

echo "  $PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
