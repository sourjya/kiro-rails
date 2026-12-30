#!/usr/bin/env bash
set -euo pipefail

# kiro-rails-export: Generate AI tool config files from kiro-rails steering files
# Exports to: .cursorrules, .github/copilot-instructions.md, AGENTS.md
#             .claude/ is delegated to scripts/export-to-claude.sh (its single owner).
#
# Usage: ./scripts/export-to-tools.sh [--all | --cursor | --claude | --copilot | --codex]
#
# The header() below stamps a generation timestamp. That is fine for the three targets
# written here (none are byte-compared by a freshness gate) but MUST NOT reach
# .claude/ - see export_claude() and task 8.

STEERING_DIR=".kiro/steering"
OVERRIDES_FILE="$STEERING_DIR/user-project-overrides.md"

# ──────────────────────────────────────────────
# Helpers
# ──────────────────────────────────────────────
header() {
  cat <<EOF
# Project Rules (auto-generated from kiro-rails steering files)
# Source: .kiro/steering/*.md
# Do not edit directly — modify the steering files and re-export.
# Generated: $(date -u +"%Y-%m-%dT%H:%M:%SZ")

EOF
}

collect_steering() {
  local output=""
  # Project overrides first (if exists)
  if [ -f "$OVERRIDES_FILE" ]; then
    output+="$(cat "$OVERRIDES_FILE")"
    output+=$'\n\n---\n\n'
  fi
  # Then all other steering files (sorted, skip overrides)
  for file in $(find "$STEERING_DIR" -name "*.md" -not -name "user-project-overrides.md" | sort); do
    output+="$(cat "$file")"
    output+=$'\n\n---\n\n'
  done
  echo "$output"
}

# ──────────────────────────────────────────────
# Exporters
# ──────────────────────────────────────────────
export_cursor() {
  echo "  → .cursorrules"
  {
    header
    collect_steering
  } > .cursorrules
}

# The Claude layer is NOT generated here. scripts/export-to-claude.sh is its single
# owner: it emits the whole tree (CLAUDE.md, settings.json hooks, agents/, commands/,
# skills/, hooks/), and the committed .claude/ tree is a release gate verified by
# scripts/check-claude-fresh.sh.
#
# Writing CLAUDE.md from here would (a) clobber that file with a degraded, differently
# -headed copy, and (b) stamp header()'s wall-clock timestamp into a checked-in
# artifact, making it non-idempotent and flipping check-claude-fresh.sh to STALE on
# every run. Delegate instead. See task 8.
export_claude() {
  echo "  → .claude/ (delegating to export-to-claude.sh)"
  bash "$(dirname "${BASH_SOURCE[0]}")/export-to-claude.sh"
}

export_copilot() {
  echo "  → .github/copilot-instructions.md"
  mkdir -p .github
  {
    header
    collect_steering
  } > .github/copilot-instructions.md
}

# ──────────────────────────────────────────────
# Codex (AGENTS.md) - size-aware projection (BUG-003 / task 78)
# ──────────────────────────────────────────────
# Codex loads at most `project_doc_max_bytes` of project instructions (default
# 32768) and truncates the rest (openai/codex core/src/agents_md.rs). A plain
# alphabetical concatenation (~121 KB) left testing-standards, session isolation
# and git discipline beyond the limit. Interim projection until the compact
# kernel projection (task 67):
#   1. a rule index first: every steering file, when it applies, and the
#      instruction to open the full file - so Codex can reach rules that are cut;
#   2. core files next, in CODEX_CORE_ORDER;
#   3. the remaining `always`/`auto` files; `manual` and `fileMatch` files are
#      index-only, as in Kiro where they do not load automatically;
#   4. a warning naming every file that starts beyond the limit.
CODEX_DOC_LIMIT="${CODEX_PROJECT_DOC_MAX_BYTES:-32768}"
# Most important first: hard stops, test-first, session safety, git, scope.
CODEX_CORE_ORDER="agent-boundaries testing-standards session-isolation git-and-focus-discipline change-discipline"

# frontmatter_value FILE KEY - value of KEY in the file's YAML frontmatter (quotes/brackets stripped).
frontmatter_value() {
  awk -v key="$2" 'NR==1 && !/^---/ {exit} NR>1 && /^---/ {exit}
    $0 ~ "^" key ":" { sub("^" key ":[[:space:]]*", ""); gsub(/[\[\]"]/, ""); print; exit }' "$1"
}

# codex_inclusion FILE - always | auto | manual | fileMatch (missing frontmatter = always, as in Kiro).
codex_inclusion() { local v; v="$(frontmatter_value "$1" inclusion)"; echo "${v:-always}"; }

# codex_index - the rule index block for AGENTS.md.
codex_index() {
  local f base inc when desc
  echo "## Rule index - read first"
  echo
  echo "Codex loads only the first ${CODEX_DOC_LIMIT} bytes of this file (\`project_doc_max_bytes\`); later rules may be cut off."
  echo "Each file below is the full rule source. Before acting in the situation it covers, open it and follow it."
  echo
  for f in "$STEERING_DIR"/*.md; do
    base="$(basename "$f")"
    inc="$(codex_inclusion "$f")"
    case "$inc" in
      fileMatch) when="on demand - when working on $(frontmatter_value "$f" fileMatchPattern)" ;;
      manual)
        when="on demand - when the task needs it"
        desc="$(frontmatter_value "$f" description | cut -c1-90)"
        [ -n "$desc" ] && when="$when ($desc)"
        ;;
      auto)      when="when relevant - $(frontmatter_value "$f" description | cut -c1-90)" ;;
      *)         when="always" ;;
    esac
    echo "- \`.kiro/steering/$base\` - $when"
  done
  echo
}

# codex_body_files - ordered list of steering files whose text goes into the body.
codex_body_files() {
  local name f
  [ -f "$OVERRIDES_FILE" ] && echo "$OVERRIDES_FILE"
  for name in $CODEX_CORE_ORDER; do
    f="$STEERING_DIR/$name.md"
    [ -f "$f" ] && echo "$f"
  done
  for f in $(find "$STEERING_DIR" -name "*.md" -not -name "user-project-overrides.md" | sort); do
    name="$(basename "$f" .md)"
    case " $CODEX_CORE_ORDER " in *" $name "*) continue ;; esac
    case "$(codex_inclusion "$f")" in manual|fileMatch) continue ;; esac
    echo "$f"
  done
}

export_codex() {
  echo "  → AGENTS.md"
  local f offset cut=""
  {
    header
    codex_index
    for f in $(codex_body_files); do
      cat "$f"
      printf '\n\n---\n\n'
    done
  } > AGENTS.md

  # Report what Codex will not see: files whose text starts beyond the limit.
  offset=$(( $(header | wc -c) + $(codex_index | wc -c) ))
  local size end
  for f in $(codex_body_files); do
    size=$(wc -c < "$f")
    end=$(( offset + size ))
    if [ "$offset" -ge "$CODEX_DOC_LIMIT" ]; then
      cut="$cut $(basename "$f")"
    elif [ "$end" -gt "$CODEX_DOC_LIMIT" ]; then
      cut="$cut $(basename "$f") (partly)"
    fi
    offset=$(( end + 7 ))   # 7 = the "\n\n---\n\n" separator
  done
  if [ "$(wc -c < AGENTS.md)" -gt "$CODEX_DOC_LIMIT" ]; then
    echo "  WARNING: AGENTS.md is $(wc -c < AGENTS.md) bytes; Codex reads only the first ${CODEX_DOC_LIMIT} (project_doc_max_bytes)."
    echo "  WARNING: cut off (reachable only through the rule index):${cut:- part of the last core file}"
  fi
}

# ──────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────
if [ ! -d "$STEERING_DIR" ]; then
  echo "Error: $STEERING_DIR not found. Run this from your project root with kiro-rails installed."
  exit 1
fi

target="${1:---all}"

echo "Exporting kiro-rails steering to AI tool configs..."

case "$target" in
  --cursor)  export_cursor ;;
  --claude)  export_claude ;;
  --copilot) export_copilot ;;
  --codex)   export_codex ;;
  --all)
    export_cursor
    export_claude
    export_copilot
    export_codex
    ;;
  *)
    echo "Usage: $0 [--all | --cursor | --claude | --copilot | --codex]"
    exit 1
    ;;
esac

echo "Done. Add generated files to .gitignore or commit them — your choice."
