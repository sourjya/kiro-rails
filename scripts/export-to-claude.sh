#!/usr/bin/env bash
# export-to-claude.sh - generate a native Claude Code setup from kiro-rails Kiro files.
#
# Single source of truth = .kiro/*. Re-run after changing steering/hooks/agents/prompts/skills.
# Produces .claude/{CLAUDE.md, settings.json, hooks/{guard-bash.sh,prompts/}, agents/, commands/, skills/,
# rules/, reference/}. Steering is placed by Kiro inclusion mode (task 92); set
# KR_CLAUDE_EXPORT=full for the old all-in-CLAUDE.md output (rollback).
#
# Anything that cannot be translated is reported on stderr, never dropped silently.
#
# Requires jq. See docs/references/kiro-to-claude-compatibility-2026-06-05.md
set -uo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

STEER=".kiro/steering"; HOOKS=".kiro/hooks"; AGENTS=".kiro/agents"; PROMPTS=".kiro/prompts"; SKILLS=".kiro/skills"
MCP_SRC=".kiro/settings/mcp.json"
OUT="${1:-.claude}"
OUT_BASE="$(dirname "$OUT")"   # .mcp.json lives at the project root, beside .claude/

command -v jq >/dev/null 2>&1 || { echo "Error: jq is required for export-to-claude.sh"; exit 1; }
[ -d "$STEER" ] || { echo "Error: $STEER not found. Run from a kiro-rails project root."; exit 1; }

# Path of the generated capability sync ledger, relative to OUT_BASE (so it lands
# at the repo root beside .claude/ on a normal run, and inside the temp tree during
# check-claude-fresh.sh - never clobbering the committed copy). See section 7.
LEDGER_REL="docs/references/kiro-claude-sync-ledger.md"

# Content hash of a source file, used by the sync ledger. This is the git blob id
# (deterministic function of file CONTENT only - no timestamp, no HEAD, no path), so
# the ledger regenerates byte-identically and check-claude-fresh.sh stays stable. A
# changed hash is exactly the signal "this artifact was upgraded"; `git log` of the
# ledger file is the human-readable upgrade history.
blob() { git hash-object "$1" 2>/dev/null | cut -c1-12; }

# Export mode (task 92). `split` (default) places each steering file by its Kiro
# inclusion mode; `full` concatenates every steering file into CLAUDE.md exactly as
# before task 92. `full` is the rollback: its output is byte-identical to the old one.
MODE="${KR_CLAUDE_EXPORT:-split}"
case "$MODE" in
  split|full) ;;
  *) echo "Error: KR_CLAUDE_EXPORT must be 'split' or 'full' (got '$MODE')."; exit 1 ;;
esac

# ── 0a) front-matter helpers ───────────────────────────────────────────────────
# Print the frontmatter `description:` as a single line, folding YAML block
# scalars (`>` / `|`) into one line. Empty output = no frontmatter description.
fm_desc() {
  # NOTE: awk's `exit` still runs the END block, so every early return must set
  # `printed` or the folded description gets emitted twice.
  awk '
    NR==1 && $0=="---" { fm=1; next }
    fm==1 && $0=="---" { if (blk && val!="") { print val; printed=1 } exit }
    fm==1 && blk==1 {
      if ($0 ~ /^[A-Za-z_][A-Za-z0-9_-]*:/) { print val; printed=1; exit }   # next key ends the block
      sub(/^[ \t]+/, ""); val = (val=="" ? $0 : val " " $0); next
    }
    fm==1 && /^description:/ {
      sub(/^description:[ \t]*/, "")
      if ($0 ~ /^[|>][-+]?$/) { blk=1; val=""; next }             # block scalar follows
      print; printed=1; exit
    }
    END { if (!printed && blk && val!="") print val }
  ' "$1"
}

# Emit the prompt body with its frontmatter block removed, so the generated command
# has exactly one frontmatter block rather than two stacked ones.
strip_fm() {
  awk '
    NR==1 && $0=="---" { fm=1; next }
    fm==1 && $0=="---" { fm=2; next }
    fm!=1
  ' "$1"
}

# fm_key FILE KEY - the raw one-line value of a top-level front-matter key, with
# surrounding quotes removed. Empty when there is no front matter or no such key.
fm_key() {
  awk -v k="$2" '
    NR==1 && $0!="---" { exit }
    NR==1 { next }
    $0=="---" { exit }
    index($0, k ":")==1 {
      v=substr($0, length(k)+2); gsub(/^[ \t]+|[ \t]+$/, "", v)
      if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v=substr(v, 2, length(v)-2)
      print v; exit
    }
  ' "$1"
}

# fm_globs FILE - the Kiro `fileMatchPattern` globs, one per line. Kiro accepts a
# single string, an inline array (`["a", "b"]`) or a YAML block list (`- a`). Quoted
# items are taken whole, so a brace glob like "**/*.{ts,tsx}" is not split on its comma.
fm_globs() {
  awk '
    function emit(s) {
      gsub(/^[ \t]+|[ \t]+$/, "", s)
      if (s ~ /^".*"$/ || s ~ /^\047.*\047$/) s=substr(s, 2, length(s)-2)
      if (s != "") print s
    }
    NR==1 && $0!="---" { exit }
    NR==1 { next }
    $0=="---" { exit }
    inlist==1 {
      if ($0 ~ /^[ \t]*-/) { v=$0; sub(/^[ \t]*-[ \t]*/, "", v); emit(v); next }
      exit
    }
    /^fileMatchPattern:/ {
      v=$0; sub(/^fileMatchPattern:[ \t]*/, "", v); gsub(/[ \t]+$/, "", v)
      if (v == "") { inlist=1; next }
      if (v ~ /^\[/) {
        sub(/^\[/, "", v); sub(/\]$/, "", v)
        if (v ~ /"/) { while (match(v, /"[^"]*"/)) { emit(substr(v, RSTART, RLENGTH)); v=substr(v, RSTART+RLENGTH) } }
        else { n=split(v, a, ","); for (i=1; i<=n; i++) emit(a[i]) }
        exit
      }
      emit(v); exit
    }
  ' "$1"
}

# ── 0b) steering placement (task 92) ────────────────────────────────────────────
# Classify every steering file by its Kiro `inclusion:` mode BEFORE anything is
# written, so a bad file stops the export with the old tree still in place.
#   always / none -> CLAUDE.md                  (Claude loads it at launch)
#   fileMatch     -> rules/<name>.md            (loads when a matching file is read/edited)
#   auto          -> skills/<name>/SKILL.md     (loads when the model judges it relevant)
#   manual        -> reference/<name>.md        (loads only when a command or user points at it)
# An unknown or malformed mode falls back to CLAUDE.md with a warning, so no rule is
# ever dropped. In `full` mode every file is `always`.
# Parallel arrays (no associative arrays, so bash 3.2 still runs this).
ST_FILES=(); ST_MODES=(); ST_TGTS=()
for sf in $(find "$STEER" -name '*.md' | sort); do
  b=$(basename "$sf"); n="${b%.md}"; m=always; tgt=CLAUDE.md
  if [ "$MODE" = split ]; then
    inc=$(fm_key "$sf" inclusion)
    case "$inc" in
      ""|always) ;;
      fileMatch)
        if [ -n "$(fm_globs "$sf")" ]; then m=fileMatch; tgt="rules/$n.md"
        else echo "  Warning: $sf has inclusion: fileMatch but no fileMatchPattern - kept in CLAUDE.md." >&2; fi ;;
      auto)
        if [ -z "$(fm_desc "$sf")" ]; then
          echo "Error: $sf has inclusion: auto but no 'description:' - Claude cannot load it as a skill. Add one." >&2
          exit 1
        fi
        if [ -e "$SKILLS/$n" ]; then
          echo "Error: $sf (inclusion: auto) would become skills/$n/, which .kiro/skills/$n already uses. Rename one." >&2
          exit 1
        fi
        m=auto; tgt="skills/$n/SKILL.md" ;;
      manual) m=manual; tgt="reference/$n.md" ;;
      *) echo "  Warning: $sf has unknown inclusion '$inc' - kept in CLAUDE.md." >&2 ;;
    esac
  fi
  ST_FILES+=("$b"); ST_MODES+=("$m"); ST_TGTS+=("$tgt")
done

rm -rf "$OUT/agents" "$OUT/commands" "$OUT/skills" "$OUT/rules" "$OUT/reference"
mkdir -p "$OUT/hooks" "$OUT/agents" "$OUT/commands"

# ── 0) steering cross-ref rewriter (shared by CLAUDE.md and commands) ──────────
# Kiro prompt/steering bodies reference sibling steering docs by their .kiro path,
# e.g. `.kiro/steering/ux-console-idiom.md`. On the Claude side that path is not the
# steering home: every steering doc is concatenated into CLAUDE.md. Left verbatim,
# the reference points at content the agent would have to re-Read instead of the
# copy already in its context - and dangles entirely if .kiro/ was not installed
# alongside .claude/. Rewrite each backticked `.kiro/steering/<f>.md` to name the
# CLAUDE.md section (the doc's H1 heading) it now lives under. The map is built once
# from the steering files themselves, so it can never drift from their real
# headings, and the transform is deterministic - generated output stays byte-stable
# for check-claude-fresh.sh. Only backticked "load this file" references are
# rewritten; bare-name mentions and HTML-comment notes are left as-is.
#
# task 92: a steering doc that `split` mode moves out of CLAUDE.md is not in CLAUDE.md,
# so a reference to it is rewritten to its real path instead (`.claude/rules/x.md`,
# `.claude/skills/x/SKILL.md` or `.claude/reference/x.md`). For moved docs a backticked
# bare name (`x.md`) is rewritten too, since it now names a file the agent must open.
# The path is the fixed `.claude/` one, like the hook prompt paths in section 6.
STEER_SED=$(mktemp)
trap 'rm -f "$STEER_SED"' EXIT
for i in "${!ST_FILES[@]}"; do
  b="${ST_FILES[$i]}"; sf="$STEER/$b"
  # Escape the search path's dots (so `.` is literal, not "any char").
  esc_path=$(printf '.kiro/steering/%s' "$b" | sed 's/[.]/\\./g')
  if [ "${ST_MODES[$i]}" != always ]; then
    esc_b=$(printf '%s' "$b" | sed 's/[.]/\\./g')
    printf 's#`%s`#`.claude/%s`#g\n' "$esc_path" "${ST_TGTS[$i]}" >> "$STEER_SED"
    printf 's#`%s`#`.claude/%s`#g\n' "$esc_b" "${ST_TGTS[$i]}" >> "$STEER_SED"
    continue
  fi
  # The doc's first markdown H1 is its CLAUDE.md section title; fall back to the
  # filename if a steering file somehow lacks one.
  h1=$(grep -m1 '^# ' "$sf" | sed 's/^# //')
  [ -z "$h1" ] && h1="$b"
  # Escape any sed metacharacters in the replacement heading (# is the s-command delimiter).
  esc_h1=$(printf '%s' "$h1" | sed 's/[&#\\]/\\&/g')
  printf 's#`%s`#the "%s" rules in `CLAUDE.md`#g\n' "$esc_path" "$esc_h1" >> "$STEER_SED"
done

# steer_body FILE - what a steering file contributes to the export. `full` mode keeps
# the file verbatim (the pre-task-92 output); `split` mode drops the Kiro front matter,
# which Claude does not read (Claude front matter, where needed, is written instead).
steer_body() { if [ "$MODE" = full ]; then cat "$1"; else strip_fm "$1"; fi; }

# ── 1) CLAUDE.md: steering concatenation (overrides first) ─────────────────────
{
  echo "# Project Rules (generated from kiro-rails steering by scripts/export-to-claude.sh)"
  echo "# Source of truth: .kiro/steering/*.md - edit there and re-run; do not edit this file."
  echo "# Capability sync ledger (what maps to what, and fidelity): $LEDGER_REL"
  echo
  # user-project-overrides.md always goes first, whatever its mode says: it is the
  # one file users edit, and it overrides the generic defaults that follow it.
  if [ -f "$STEER/user-project-overrides.md" ]; then steer_body "$STEER/user-project-overrides.md"; printf '\n\n---\n\n'; fi
  for i in "${!ST_FILES[@]}"; do
    b="${ST_FILES[$i]}"
    [ "$b" = user-project-overrides.md ] && continue
    [ "${ST_MODES[$i]}" = always ] || continue
    steer_body "$STEER/$b"; printf '\n\n---\n\n'
  done
  # The generated index: every steering doc that loads later, so the agent still
  # knows it exists and where it is (task 92 requirement 5).
  if [ "$MODE" = split ] && printf '%s\n' "${ST_MODES[@]}" | grep -qv '^always$'; then
    echo "# Rules loaded on demand (generated)"
    echo
    echo "These steering docs are not in this file. Claude Code loads each one when its"
    echo "trigger fires; open the path yourself when the trigger applies and it is not loaded."
    echo
    for i in "${!ST_FILES[@]}"; do
      b="${ST_FILES[$i]}"; n="${b%.md}"
      case "${ST_MODES[$i]}" in
        fileMatch) when="when a file matching $(fm_globs "$STEER/$b" | sed 's/.*/`&`/' | paste -sd ' ' - | sed 's/ /, /g') is read or edited" ;;
        auto)      when="when relevant: $(fm_desc "$STEER/$b")" ;;
        manual)    when="only when a command or the user points to it" ;;
        *)         continue ;;
      esac
      printf -- '- **%s** - loads %s - `.claude/%s`\n' "$n" "$when" "${ST_TGTS[$i]}"
    done
  fi
} | sed -f "$STEER_SED" > "$OUT/CLAUDE.md"

# ── 2) PreToolUse guard script ─────────────────────────────────────────────────
cp scripts/claude-guard-bash.sh "$OUT/hooks/guard-bash.sh"
chmod +x "$OUT/hooks/guard-bash.sh"

# ── 3) commands from prompts ───────────────────────────────────────────────────
# Claude routes slash commands by their `description` frontmatter, so it must be a
# real one-line summary. Read it from the prompt's own frontmatter; never fall back
# to "first non-empty line" (that yields `---`, `<!--`, or a truncated sentence).

# fm_desc and strip_fm are defined in section 0a (the steering placement needs them first).
nodesc=()
for f in "$PROMPTS"/*.md; do
  [ -e "$f" ] || continue
  name=$(basename "$f" .md)
  desc=$(fm_desc "$f")
  if [ -z "$desc" ]; then
    nodesc+=("$name")
    desc="Kiro review prompt: $name"   # placeholder - routing will be poor until fixed
  fi
  { printf -- '---\ndescription: "%s"\n---\n\n' "${desc//\"/\'}"; strip_fm "$f" | sed -f "$STEER_SED"; } > "$OUT/commands/$name.md"
done

# ── 4) agents from .kiro/agents/*.json ─────────────────────────────────────────
# Returns a SPACE-SEPARATED list of Claude tools, because some Kiro tools have no
# single counterpart and are instead subsumed by several. Empty means genuinely
# unmappable - the caller reports those, since a silent drop is a capability loss.
#
#   code      - read-only code inspection. Sits in read-only agents' allowlists
#               (ux-red-team: "Do NOT write or modify any files"). Its Claude
#               analogue is plain read access; it is NOT Edit/Write.
#   knowledge - retrieval over the agent's declared `resources:`, which are file
#               globs. Reading those is Read + Glob.
#
# Both are therefore subsumed by tools those agents already hold, so mapping them
# is a no-op on capability. That is deliberate and load-bearing: the emitted
# frontmatter must not change. See task 10.
map_tool() { case "$1" in
  read) echo Read;; write) echo Write;; edit) echo Edit;;
  grep) echo Grep;; glob) echo Glob;; shell) echo Bash;;
  web_search) echo WebSearch;; web_fetch) echo WebFetch;;
  code) echo "Read Grep Glob";; knowledge) echo "Read Glob";;
  *) echo "";; esac; }
droptools=()
for f in "$AGENTS"/*.json; do
  [ -e "$f" ] || continue
  name=$(jq -r '.name' "$f"); desc=$(jq -r '.description' "$f")
  ctools=""
  # `allowedTools` is the restriction and wins over `tools`: an agent may declare a
  # tool it is not permitted to use (code-security-reviewer lists `shell` but does
  # not allow it). Reading `tools` here would hand a sandboxed reviewer Bash.
  for t in $(jq -r '(.allowedTools // .tools // [])[]' "$f"); do
    m=$(map_tool "$t")
    if [ -z "$m" ]; then droptools+=("$name:$t"); continue; fi
    # A subsumed tool expands to several Claude tools, most of which the agent
    # already has. Dedupe on whole-word match so `Read` never matches inside a
    # longer name, and so ordering stays stable for byte-comparable output.
    for one in $m; do
      case " $ctools " in *" $one,"*|*" $one "*) continue ;; esac
      ctools+="${ctools:+, }$one"
    done
  done
  # FAIL CLOSED. A Claude subagent with no `tools:` frontmatter inherits EVERY tool,
  # including Write and Bash. If nothing mapped, a Kiro agent that was deliberately
  # sandboxed (read-only reviewers, red-teamers) would silently become fully
  # privileged. Degrade to Read rather than emit an unrestricted agent.
  if [ -z "$ctools" ]; then
    echo "  Warning: agent '$name' has no Claude-mappable tools; failing closed to 'Read'." >&2
    ctools="Read"
  fi
  # strip_fm: the referenced prompt may carry its own frontmatter (agents often point
  # at a .kiro/prompts/*.md via file://). Inlining it verbatim would stack a second
  # frontmatter block inside the agent body.
  ref=$(jq -r '.prompt // ""' "$f"); body=""
  case "$ref" in
    file://*) p="$AGENTS/${ref#file://}"; [ -f "$p" ] && body=$(strip_fm "$p") ;;
    "") ;; *) body="$ref" ;;
  esac
  # task 92: agent bodies point at steering docs too (ux-reviewer -> ux-console-idiom).
  # In split mode those docs move, so rewrite the references like commands get.
  # `full` mode leaves agents exactly as before.
  [ "$MODE" = split ] && body=$(printf '%s\n' "$body" | sed -f "$STEER_SED")
  { printf -- '---\nname: %s\ndescription: "%s"\n' "$name" "${desc//\"/\'}"
    printf 'tools: %s\n' "$ctools"
    printf -- '---\n\n%s\n' "$body"; } > "$OUT/agents/$name.md"
done

# ── 5) skills (format compatible - copy) ───────────────────────────────────────
[ -d "$SKILLS" ] && cp -r "$SKILLS" "$OUT/skills"

# ── 5b) steering docs that load on demand (task 92, split mode only) ────────────
# Written after the skills copy above, which replaces the whole skills/ tree.
# Rules get Claude `paths:` front matter (Claude loads the file when a matching file
# is read or edited); skills get `name` (from the file name, since Kiro steering has
# no name key) and `description`; reference docs get no front matter at all.
for i in "${!ST_FILES[@]}"; do
  b="${ST_FILES[$i]}"; sf="$STEER/$b"; n="${b%.md}"; dst="$OUT/${ST_TGTS[$i]}"
  case "${ST_MODES[$i]}" in
    always) continue ;;
    fileMatch)
      mkdir -p "$OUT/rules"
      { echo '---'; echo 'paths:'
        fm_globs "$sf" | while IFS= read -r g; do printf '  - "%s"\n' "${g//\"/\\\"}"; done
        echo '---'; strip_fm "$sf" | sed -f "$STEER_SED"; } > "$dst" ;;
    auto)
      d=$(fm_desc "$sf")
      mkdir -p "$OUT/skills/$n"
      { printf -- '---\nname: %s\ndescription: "%s"\n---\n' "$n" "${d//\"/\'}"
        strip_fm "$sf" | sed -f "$STEER_SED"; } > "$dst" ;;
    manual)
      mkdir -p "$OUT/reference"
      strip_fm "$sf" | sed -f "$STEER_SED" > "$dst" ;;
  esac
done

# ── 6) settings.json: translate hooks + add PreToolUse guard + permissions ─────
# Build a JSON array of {type:"command", command:<arg>} from command strings (safe via --arg).
to_entries() {
  local out='[]' c
  for c in "$@"; do
    [ -z "$c" ] && continue
    out=$(jq -c --arg c "$c" '. + [{type:"command", command:$c}]' <<<"$out")
  done
  printf '%s' "$out"
}

# Kiro hooks have two action shapes:
#   then.type == "command"  -> then.command, a shell string
#   then.type == "askAgent" -> then.prompt, an instruction for the agent
# Claude has no "ask the agent" hook type, but it does surface hook stdout to the
# model, so an askAgent prompt is faithfully emulated by a command that prints it.
# The prompt is written to a file and `cat`-ed rather than inlined, because these
# prompts are multi-line and contain quotes, backticks and $ - inlining them into a
# shell string is a quoting minefield.
PROMPTDIR="$OUT/hooks/prompts"
rm -rf "$PROMPTDIR"; mkdir -p "$PROMPTDIR"

# `pre` and `preedit` are both PreToolUse, split by matcher: `pre` gates the Bash
# tool, `preedit` gates the file-writing tools. Claude keys PreToolUse entries by
# matcher, so they cannot share one bucket.
ups=(); post=(); pre=(); preedit=(); stop=(); skipped=(); unmapped=()
# led_hooks accumulates one sync-ledger row per hook, captured INLINE so the ledger
# reflects the export's actual disposition of each hook rather than a re-derivation
# that could drift from this logic. Row: "name<TAB>blob<TAB>target<TAB>fidelity<TAB>note".
led_hooks=()
# BUG-004 / task 80: Kiro CLI V3 ignores `.kiro.hook` files, so the hook source is
# now `.kiro/hooks/*.json` ({"version":"v1","hooks":[{name, trigger, matcher?, action,
# timeout?, enabled?}]}). Leftover legacy files are reported, never exported.
for h in "$HOOKS"/*.kiro.hook; do
  [ -e "$h" ] || continue
  echo "  ! legacy hook $(basename "$h") ignored (Kiro V3 does not load it) - convert: bash scripts/migrate-kiro-hooks.sh" >&2
done
# Shell-tool matcher written by migrate-kiro-hooks.sh; Claude's equivalent is matcher "Bash".
KIRO_SHELL_RE='execute_bash'
for h in "$HOOKS"/*.json; do
  [ -e "$h" ] || continue
  hf=$(basename "$h"); hb=$(blob "$h")
  if ! jq -e '.version == "v1" and (.hooks | type) == "array"' "$h" >/dev/null 2>&1; then
    skipped+=("$hf")
    led_hooks+=("$hf	$hb	(none)	dropped	not a v1 hook file")
    continue
  fi
  n=$(jq '.hooks | length' "$h")
  for ((i = 0; i < n; i++)); do
    e=$(jq -c ".hooks[$i]" "$h")
    hname=$(basename "$h" .json); label="$hf"
    if [ "$n" -gt 1 ]; then hname="$hname-$i"; label="$hf#$i"; fi
    if [ "$(jq -r 'if .enabled == false then "false" else "true" end' <<<"$e")" = "false" ]; then
      led_hooks+=("$label	$hb	(none)	dropped	disabled in .kiro")
      continue
    fi
    trig=$(jq -r '.trigger // ""' <<<"$e")
    matcher=$(jq -r '.matcher // ""' <<<"$e")
    atype=$(jq -r '.action.type // ""' <<<"$e")

    # Kiro `agent` actions append a prompt; Claude surfaces hook stdout to the model,
    # so the prompt is staged in a file and printed (multi-line, quote-heavy text
    # cannot be inlined safely). Fixed .claude/ path: see check-claude-fresh.sh.
    case "$atype" in
      command) cmd=$(jq -r '.action.command // ""' <<<"$e") ;;
      agent)   jq -r '.action.prompt // ""' <<<"$e" > "$PROMPTDIR/$hname.txt"
               cmd="cat .claude/hooks/prompts/$hname.txt" ;;
      *)       cmd="" ;;
    esac
    if [ -z "$cmd" ]; then
      unmapped+=("$label (action.type=${atype:-none})")
      led_hooks+=("$label	$hb	(none)	dropped	unsupported action.type=${atype:-none}")
      continue
    fi

    mapped=1; htgt=""; [ "$atype" = agent ] && hfid=adapted || hfid=verbatim
    case "$trig" in
      UserPromptSubmit) ups+=("$cmd");  htgt="settings.json UserPromptSubmit" ;;
      Stop)             stop+=("$cmd"); htgt="settings.json Stop" ;;
      # File triggers -> PostToolUse on the write tools. Kiro's matcher is a regex on
      # the file path; apply it to Claude's tool_input.file_path so the hook only runs
      # for the files it was written for, and pass the event on to the command.
      PostFileSave|PostFileCreate)
        if [ -n "$matcher" ]; then
          if [[ "$matcher" == *"'"* ]]; then
            unmapped+=("$label (matcher contains a single quote)"); mapped=0
          else
            cmd="IN=\$(cat); FP=\$(printf '%s' \"\$IN\" | bash scripts/lib/hook-input.sh file_path); if printf '%s' \"\$FP\" | grep -qE '$matcher'; then printf '%s' \"\$IN\" | { $cmd; }; else echo OK; fi"
          fi
        fi
        [ "$mapped" -eq 1 ] && { post+=("$cmd"); htgt="settings.json PostToolUse (Edit/Write)"; } ;;
      # Shell-tool hooks -> PreToolUse matcher Bash. Commit-time hooks already limit
      # themselves to commits inside the command (migrate-kiro-hooks.sh).
      PreToolUse)
        if [[ "$matcher" == *"$KIRO_SHELL_RE"* ]]; then
          pre+=("$cmd"); htgt="settings.json PreToolUse (Bash)"
        else
          unmapped+=("$label (PreToolUse matcher '${matcher:-none}' has no Claude equivalent)"); mapped=0
        fi ;;
      # Kiro fires PreTaskExec once per spec task; Claude has no per-task event.
      # Approximate with PreToolUse on the write tools, gated on a UI file path - the
      # moment "coding begins" that ux-preflight-gate targets. Noisier than Kiro (per
      # UI-file write, not per task) but non-blocking. See compatibility doc.
      PreTaskExec)
        preedit+=("IN=\$(cat); printf '%s' \"\$IN\" | jq -r '.tool_input.file_path // empty' | grep -qiE '\\.(tsx|jsx|css|scss)\$' && $cmd || echo OK")
        htgt="settings.json PreToolUse (Edit/Write)"; hfid=lossy ;;
      *) unmapped+=("$label (trigger=${trig:-none}, no Claude event)"); mapped=0 ;;
    esac
    # Drop a staged prompt whose hook did not map: check-claude-fresh.sh diffs the
    # whole tree, so an unreferenced file is indistinguishable from drift.
    if [ "$mapped" -eq 0 ]; then
      rm -f "$PROMPTDIR/$hname.txt"
      led_hooks+=("$label	$hb	(none)	dropped	trigger=$trig has no Claude event")
    else
      led_hooks+=("$label	$hb	$htgt	$hfid	trigger=$trig")
    fi
  done
done

ups_json=$(to_entries "${ups[@]:-}")
post_json=$(to_entries "${post[@]:-}")
pre_json=$(to_entries "${pre[@]:-}")
preedit_json=$(to_entries "${preedit[@]:-}")
stop_json=$(to_entries "${stop[@]:-}")

# ── 6b) MCP: enabled servers -> project-root .mcp.json; autoApprove -> permissions ─
# Claude reads .mcp.json from the project root (not .claude/). Kiro-specific fields
# (disabled, autoApprove) have no place in .mcp.json: disabled servers are omitted,
# and autoApprove tools become settings.json permissions (mcp__<server>__<tool>).
mcp_perms='[]'
if [ -f "$MCP_SRC" ] && jq empty "$MCP_SRC" 2>/dev/null; then
  enabled=$(jq '[ (.mcpServers // {}) | to_entries[] | select(.value.disabled != true) ] | length' "$MCP_SRC")
  if [ "$enabled" -gt 0 ]; then
    jq '{ mcpServers: ( (.mcpServers // {}) | to_entries
          | map(select(.value.disabled != true))
          | map({ key: .key,
                  value: (.value | {command, args, env, type, url, headers}
                          | with_entries(select(.value != null))) })
          | from_entries ) }' "$MCP_SRC" > "$OUT_BASE/.mcp.json"
    echo "  + $OUT_BASE/.mcp.json ($enabled enabled MCP server(s))"
  fi
  mcp_perms=$(jq -c '[ (.mcpServers // {}) | to_entries[]
                       | select(.value.disabled != true) | .key as $n
                       | (.value.autoApprove // [])[] | "mcp__\($n)__\(.)" ]' "$MCP_SRC")
fi

# The cross-repo guard must stay FIRST in the Bash matcher: it can hard-block a
# destructive git call (exit 2), and there is no point running the other pre-hooks
# on a command that is about to be refused.
jq -n --argjson ups "$ups_json" --argjson post "$post_json" --argjson pre "$pre_json" \
      --argjson preedit "$preedit_json" \
      --argjson stop "$stop_json" --argjson mcpperms "$mcp_perms" '
{
  "$schema": "https://json.schemastore.org/claude-code-settings.json",
  hooks: (
    {}
    + (if ($ups|length)  > 0 then {UserPromptSubmit: [ {hooks: $ups} ]} else {} end)
    + {PreToolUse: (
        [ {matcher: "Bash", hooks: ([ {type: "command", command: "bash .claude/hooks/guard-bash.sh"} ] + $pre)} ]
        + (if ($preedit|length) > 0 then [ {matcher: "Edit|Write|MultiEdit", hooks: $preedit} ] else [] end)
      )}
    + (if ($post|length) > 0 then {PostToolUse: [ {matcher: "Edit|Write|MultiEdit", hooks: $post} ]} else {} end)
    + (if ($stop|length) > 0 then {Stop: [ {hooks: $stop} ]} else {} end)
  )
}
+ (if ($mcpperms|length) > 0 then {permissions: {allow: ($mcpperms | unique)}} else {} end)
' > "$OUT/settings.json"

# ── 7) capability sync ledger ──────────────────────────────────────────────────
# A generated, content-addressed map of every .kiro source artifact to its Claude
# target and the fidelity of that translation. Emitted every run as a byproduct of
# the export above (hook rows were captured inline; the rest are derived here from
# the same globs the export itself walks), so it cannot drift from what shipped.
# Written via OUT_BASE like .mcp.json, and diffed by check-claude-fresh.sh.
# Deterministic: hashes are git blob ids of CONTENT, rows are sorted, and no
# timestamp or HEAD is embedded - so a diff on this file names exactly which
# artifacts changed since the last sync, which is the whole point.
LEDGER_OUT="$OUT_BASE/$LEDGER_REL"
mkdir -p "$(dirname "$LEDGER_OUT")"
{
  echo "# Kiro → Claude Capability Sync Ledger"
  echo
  echo "GENERATED by scripts/export-to-claude.sh - do not edit by hand."
  echo "Regenerate: bash scripts/export-to-claude.sh && git add .claude .mcp.json $LEDGER_REL"
  echo "check-claude-fresh.sh verifies this file is in sync with .kiro/ source."
  echo
  echo "Each row maps a .kiro source to its generated Claude target. **Hash** is the git"
  echo "blob id of the source *content*: upgrade a Kiro prompt/steering/agent and its hash"
  echo "changes here, so a \`git diff\` on this file tells a freshly-started Claude exactly"
  echo "which capabilities moved, and \`git log -p $LEDGER_REL\` is the upgrade history."
  echo
  echo "**Fidelity:** \`verbatim\` copied unchanged · \`adapted\` reshaped but complete ·"
  echo "\`lossy\` approximated (semantics differ - see the note) · \`dropped\` not represented"
  echo "on the Claude side."
  echo
  if [ "$MODE" = full ]; then
  echo "## Steering → CLAUDE.md"
  echo
  echo "| Source (.kiro/steering) | Hash | Claude target | Fidelity | Notes |"
  echo "|---|---|---|---|---|"
  for sf in $(find "$STEER" -name '*.md' | sort); do
    b=$(basename "$sf")
    if [ "$b" = "user-project-overrides.md" ]; then
      note="concatenated first; the only steering file meant to be edited"
    else
      note="concatenated; \`.kiro/steering\` cross-refs rewritten to CLAUDE.md sections"
    fi
    printf '| `%s` | `%s` | `CLAUDE.md` | adapted | %s |\n' "$b" "$(blob "$sf")" "$note"
  done
  echo
  else
  # task 92 split mode: each steering doc is placed by its Kiro inclusion mode.
  echo "## Steering → Claude (placed by inclusion mode)"
  echo
  echo "| Source (.kiro/steering) | Hash | Claude target | Fidelity | Notes |"
  echo "|---|---|---|---|---|"
  for i in "${!ST_FILES[@]}"; do
    b="${ST_FILES[$i]}"
    case "${ST_MODES[$i]}" in
      always)
        if [ "$b" = "user-project-overrides.md" ]; then
          note="always; concatenated first; the only steering file meant to be edited"
        else
          note="always; concatenated, front matter stripped; cross-refs rewritten"
        fi ;;
      fileMatch) note="fileMatch; Claude path rule, \`paths\` from \`fileMatchPattern\`; loads on read/edit of a matching file" ;;
      auto)      note="auto; Claude skill, \`name\` from file name, \`description\` kept; loads when relevant" ;;
      manual)    note="manual; no front matter; loads only when a command or the user points to it" ;;
    esac
    printf '| `%s` | `%s` | `%s` | adapted | %s |\n' "$b" "$(blob "$STEER/$b")" "${ST_TGTS[$i]}" "$note"
  done
  echo
  echo "**Known limit (task 92):** a path rule (\`rules/\`) loads when the agent reads or"
  echo "edits a matching file with Claude's file tools. It does NOT load when the agent"
  echo "changes a matching file through a shell command. Rollback to the old single-file"
  echo "export: \`KR_CLAUDE_EXPORT=full bash scripts/export-to-claude.sh\`."
  echo
  fi
  echo "## Prompts → commands (slash-commands)"
  echo
  echo "| Source (.kiro/prompts) | Hash | Claude target | Fidelity | Notes |"
  echo "|---|---|---|---|---|"
  for f in $(find "$PROMPTS" -name '*.md' | sort); do
    n=$(basename "$f" .md)
    printf '| `%s.md` | `%s` | `commands/%s.md` | adapted | frontmatter reduced to `description`; cross-refs rewritten |\n' "$n" "$(blob "$f")" "$n"
  done
  echo
  echo "## Agents → subagents"
  echo
  echo "| Source (.kiro/agents) | Hash | Claude target | Fidelity | Notes |"
  echo "|---|---|---|---|---|"
  for f in $(find "$AGENTS" -name '*.json' | sort); do
    n=$(jq -r '.name' "$f")
    afid=adapted; anote="tools mapped; \`resources\` globs folded into read access"
    for d in "${droptools[@]:-}"; do case "$d" in "$n:"*) afid=lossy; anote="$anote; dropped ${d#*:}";; esac; done
    printf '| `%s` | `%s` | `agents/%s.md` | %s | %s |\n' "$(basename "$f")" "$(blob "$f")" "$n" "$afid" "$anote"
  done
  echo
  if [ -d "$SKILLS" ]; then
    echo "## Skills → skills (verbatim copy)"
    echo
    echo "| Source (.kiro/skills) | Hash | Claude target | Fidelity | Notes |"
    echo "|---|---|---|---|---|"
    for d in $(find "$SKILLS" -mindepth 1 -maxdepth 1 -type d | sort); do
      s=$(basename "$d")
      [ -f "$d/SKILL.md" ] && printf '| `skills/%s/SKILL.md` | `%s` | `skills/%s/` | verbatim | copied as-is |\n' "$s" "$(blob "$d/SKILL.md")" "$s"
    done
    echo
  fi
  echo "## Hooks → settings.json"
  echo
  echo "| Source (.kiro/hooks) | Hash | Claude target | Fidelity | Notes |"
  echo "|---|---|---|---|---|"
  printf '%s\n' "${led_hooks[@]:-}" | sort | while IFS=$'\t' read -r nm hh tg fd nt; do
    [ -z "$nm" ] && continue
    printf '| `%s` | `%s` | %s | %s | %s |\n' "$nm" "$hh" "$tg" "$fd" "$nt"
  done
  echo
  echo "## Generated (no single .kiro source)"
  echo
  echo "- \`skills/kiro-rails/SKILL.md\` - the discoverable capability index, generated from every command, skill, agent, and steering rule above (task 15)."
} > "$LEDGER_OUT"
echo "  + $LEDGER_OUT"

# ── 8) kiro-rails index skill (single discoverable entry point) ────────────────
# The whole toolbox is only useful if an agent can find it. Review capabilities
# ship as slash-commands (explicit /), which the model does not surface on its own,
# and there is no one place that says "here is everything kiro-rails offers, and
# when to reach for each." This generates that place: a single routing skill whose
# description carries discovery triggers, listing every command/skill/agent with a
# one-line when-to-use pulled from each artifact's own frontmatter/description. It
# is derived from the same sources the export already walks, so it cannot drift; it
# routes, it does not duplicate the work of the things it lists.
IDX="$OUT/skills/kiro-rails"
mkdir -p "$IDX"
{
  printf -- '---\nname: kiro-rails\n'
  printf 'description: "%s"\n' "Index of the kiro-rails engineering toolbox in this repo: every review command, spec workflow, subagent, and steering rule, with when to use each. Load this to decide which review or workflow to run, or to discover what kiro-rails offers. Routing only - each entry points at its own command, skill, or agent."
  printf -- '---\n\n'
  echo "# kiro-rails toolbox"
  echo
  echo "GENERATED by scripts/export-to-claude.sh from .kiro/ - do not edit by hand."
  echo "This is a routing index: it points you at the right command, skill, agent, or"
  echo "steering section; it does not do the work itself. The full source→target map"
  echo "with fidelity grades is in \`$LEDGER_REL\`."
  echo
  echo "## Review commands"
  echo
  echo "Invoke as \`/<name>\`. Each audits one dimension; see the \"Periodic Review Policy\""
  echo "section of \`CLAUDE.md\` for when each triggers and the recommended sequencing."
  echo
  for f in $(find "$PROMPTS" -name '*.md' | sort); do
    n=$(basename "$f" .md); d=$(fm_desc "$f")
    printf -- '- **/%s** - %s\n' "$n" "${d:-review prompt}"
  done
  echo
  echo "## Skills"
  echo
  echo "Invoke by name (the model also auto-surfaces them by their triggers)."
  echo
  for sk in $(find "$SKILLS" -mindepth 1 -maxdepth 1 -type d | sort); do
    s=$(basename "$sk"); [ "$s" = kiro-rails ] && continue
    [ -f "$sk/SKILL.md" ] || continue
    d=$(fm_desc "$sk/SKILL.md")
    printf -- '- **%s** - %s\n' "$s" "${d:-skill}"
  done
  echo
  echo "## Subagents"
  echo
  echo "Spawn via the Agent/Task tool for restricted, focused work (most are read-only)."
  echo
  for a in $(find "$AGENTS" -name '*.json' | sort); do
    n=$(jq -r '.name' "$a"); d=$(jq -r '.description' "$a")
    printf -- '- **%s** - %s\n' "$n" "$d"
  done
  echo
  echo "## Spec-driven workflow"
  echo
  echo "For feature-sized work (a new capability, multi-file/multi-layer, new"
  echo "endpoints/models/UI), follow the Kiro spec cycle rather than coding ad hoc:"
  echo "**spec-propose** → **spec-implement** → **spec-verify** → **spec-archive** (the"
  echo "skills above). Specs live under \`.kiro/specs/\`."
  echo
  if [ "$MODE" = full ]; then
  echo "## Engineering rules (always loaded)"
  echo
  echo "Every steering rule is concatenated into \`CLAUDE.md\`. Start with **Agent"
  echo "Boundaries** (the hard stops), then **Git & Focus Discipline**, **Change"
  echo "Discipline**, **Testing Standards**, and **Database Conventions**. The review"
  echo "commands above exist to enforce these rules."
  else
  echo "## Engineering rules"
  echo
  echo "Always-on steering rules are in \`CLAUDE.md\`. Start with **Agent Boundaries**"
  echo "(the hard stops), then **Git & Focus Discipline**, **Change Discipline**,"
  echo "**Testing Standards**, and **Database Conventions**. The review commands above"
  echo "exist to enforce these rules."
  echo
  echo "Other steering rules load on demand (listed at the end of \`CLAUDE.md\` too):"
  echo
  for i in "${!ST_FILES[@]}"; do
    [ "${ST_MODES[$i]}" = always ] && continue
    printf -- '- **%s** (%s) - `.claude/%s`\n' "${ST_FILES[$i]%.md}" "${ST_MODES[$i]}" "${ST_TGTS[$i]}"
  done
  fi
} > "$IDX/SKILL.md"
echo "  + $IDX/SKILL.md"

nhooks=$(( ${#ups[@]} + ${#post[@]} + ${#pre[@]} + ${#preedit[@]} + ${#stop[@]} ))
echo "Generated $OUT/ : CLAUDE.md, settings.json, hooks/guard-bash.sh, $(ls "$OUT/agents" | wc -l | tr -d ' ') agents, $(ls "$OUT/commands" | wc -l | tr -d ' ') commands, $([ -d "$OUT/skills" ] && ls "$OUT/skills" | wc -l | tr -d ' ' || echo 0) skills, $nhooks hooks."

# Every drop is reported. A silently-dropped hook or description is how the Claude
# layer diverged from .kiro/ in the first place.
if [ "${#skipped[@]}" -gt 0 ]; then
  echo "  Note: ${#skipped[@]} hook(s) skipped (not valid JSON, not translated): ${skipped[*]}" >&2
fi
if [ "${#unmapped[@]}" -gt 0 ]; then
  echo "  Warning: ${#unmapped[@]} enabled hook(s) have no Claude equivalent and were NOT exported:" >&2
  printf '    - %s\n' "${unmapped[@]}" >&2
fi
if [ "${#droptools[@]}" -gt 0 ]; then
  echo "  Note: ${#droptools[@]} agent tool(s) dropped (no Claude equivalent): ${droptools[*]}" >&2
fi
if [ "${#nodesc[@]}" -gt 0 ]; then
  echo "  Warning: ${#nodesc[@]} prompt(s) lack a frontmatter 'description:' - Claude cannot route them well:" >&2
  printf '    - .kiro/prompts/%s.md\n' "${nodesc[@]}" >&2
fi
if [ "${#skipped[@]}" -gt 0 ] || [ "${#unmapped[@]}" -gt 0 ]; then
  echo "  See docs/references/kiro-to-claude-compatibility-2026-06-05.md" >&2
fi
