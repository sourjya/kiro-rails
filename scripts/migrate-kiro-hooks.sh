#!/usr/bin/env bash
# migrate-kiro-hooks.sh - convert legacy `.kiro.hook` files to the Kiro hook
# format that Kiro CLI V3 and Kiro IDE 1.0+ load: `.kiro/hooks/<id>.json`.
#
# Why (BUG-004 / task 80): a live check on kiro-cli 3.10.2 (2026-12-12) showed that
# `.kiro.hook` files (`when`/`then`) never fire, while `.json` files with
# {"version":"v1","hooks":[{name, trigger, matcher, action}]} do. Every Kiro Rails
# hook was therefore inert in Kiro CLI V3.
#
# Mapping (verified against the installed Kiro agent server and a live probe):
#   when.type / trigger.type      -> trigger
#     fileEdited|fileEdit|fileSave -> PostFileSave     fileCreated -> PostFileCreate
#     fileDeleted -> PostFileDelete                    userPromptSubmit|promptSubmit -> UserPromptSubmit
#     agentStop|stop -> Stop                           preToolUse / postToolUse -> PreToolUse / PostToolUse
#     preTaskExecution -> PreTaskExec                  postTaskExecution -> PostTaskExec
#     userTriggered -> Manual                          agentSpawn -> SessionStart
#     beforeCommit -> PreToolUse on the shell tool; the command runs only when the
#                     shell command is a commit (Kiro V3 has no commit event)
#   when.patterns / trigger.filePattern (globs) -> matcher (one regex, matched
#     against the absolute file path, anchored at a path boundary)
#   when.toolTypes ["shell"]   -> matcher ^(execute_bash|execute_pwsh)$
#   then.type runCommand|command -> action {type: command}; askAgent|agent -> {type: agent}
#   `${filePath}` in a command -> read from the stdin event via scripts/lib/hook-input.sh
#   then.timeout -> hook-level `timeout` (seconds); `enabled` and `description` kept
#
# Usage: bash scripts/migrate-kiro-hooks.sh [--force] [HOOKS_DIR]   (default .kiro/hooks)
#   Writes <name>.json beside each <name>.kiro.hook. Existing .json files are kept
#   unless --force. Does NOT delete the old files (remove them with `git rm`, one per
#   file). Requires jq. Exit 1 if any file could not be converted.
set -uo pipefail

FORCE=0
if [ "${1:-}" = "--force" ]; then FORCE=1; shift; fi
DIR="${1:-.kiro/hooks}"
[ -d "$DIR" ] || { echo "ERROR: hooks directory not found: $DIR" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required (https://jqlang.github.io/jq/)" >&2; exit 1; }

# Shell tools in Kiro V3 (seen in the probe event: tool_name "execute_bash").
SHELL_MATCHER='^(execute_bash|execute_pwsh)$'
# Helper that reads one field of the hook event from stdin (works under Kiro and Claude).
HELPER='bash scripts/lib/hook-input.sh'

# ──────────────────────────────────────────────
# Helpers
# ──────────────────────────────────────────────

# glob2re GLOB - one glob as an ERE/JS-compatible regex anchored at a path
# boundary: `**/` -> any folders, `**` -> anything, `*` -> within one folder,
# `?` -> one character, `{a,b}` -> (a|b). Matched against absolute paths, so a
# relative glob like docs/bugs/*.md must start at "/" or the string start.
glob2re() {
  local re
  # shellcheck disable=SC2016 # `$` in the sed bracket is a regex character to escape, not a shell expansion
  re="$(printf '%s' "$1" | sed -E \
    -e 's/[].+^$()|[\\]/\\&/g' \
    -e 's#\*\*/#\x01#g' -e 's#\*\*#\x02#g' \
    -e 's#\*#[^/]*#g' -e 's#\?#[^/]#g' \
    -e 's#\x01#(.*/)?#g' -e 's#\x02#.*#g' \
    -e 's#\{([^}]*)\}#(\1)#g')"
  # Commas only occur inside braces in these globs; inside the (..) they become alternation.
  re="$(printf '%s' "$re" | sed -E ':a; s/\(([^()]*),([^()]*)\)/(\1|\2)/; ta')"
  printf '(^|/)%s$' "$re"
}

# globs2re GLOB... - alternation of several globs.
globs2re() {
  local g out=""
  for g in "$@"; do
    [ -n "$out" ] && out="$out|"
    out="$out($(glob2re "$g"))"
  done
  printf '%s' "$out"
}

# map_trigger OLD - new trigger name, or empty when unknown.
map_trigger() {
  case "$1" in
    fileEdited|fileEdit|fileSave) echo PostFileSave ;;
    fileCreated) echo PostFileCreate ;;
    fileDeleted) echo PostFileDelete ;;
    userPromptSubmit|promptSubmit) echo UserPromptSubmit ;;
    agentStop|stop) echo Stop ;;
    preToolUse) echo PreToolUse ;;
    postToolUse) echo PostToolUse ;;
    preTaskExecution) echo PreTaskExec ;;
    postTaskExecution) echo PostTaskExec ;;
    userTriggered) echo Manual ;;
    agentSpawn) echo SessionStart ;;
    beforeCommit) echo PreToolUse ;;
    *) echo "" ;;
  esac
}

# ──────────────────────────────────────────────
# Convert
# ──────────────────────────────────────────────
FAILURES=0
CONVERTED=0
for f in "$DIR"/*.kiro.hook; do
  [ -e "$f" ] || continue
  base="$(basename "$f" .kiro.hook)"
  out="$DIR/$base.json"
  if [ -e "$out" ] && [ "$FORCE" -eq 0 ]; then
    echo "skip   $base.kiro.hook (already has $base.json; use --force to overwrite)"
    continue
  fi
  if ! jq empty "$f" 2>/dev/null; then
    echo "FAILED $base.kiro.hook: not valid JSON"; FAILURES=$((FAILURES + 1)); continue
  fi

  # Old files use when/then (Kiro IDE 0.x) or trigger/action (bug-scribe); read both.
  old_event="$(jq -r '.when.type // .trigger.type // empty' "$f")"
  action_type="$(jq -r '.then.type // .action.type // empty' "$f")"
  trigger="$(map_trigger "$old_event")"
  if [ -z "$trigger" ]; then
    echo "FAILED $base.kiro.hook: event type '$old_event' has no Kiro V3 trigger"; FAILURES=$((FAILURES + 1)); continue
  fi

  # Matcher: file globs, or the shell tool.
  matcher=""
  mapfile -t globs < <(jq -r '(.when.patterns // [])[], (.trigger.filePattern // empty)' "$f")
  tooltype="$(jq -r '(.when.toolTypes // [])[0] // empty' "$f")"
  if [ "${#globs[@]}" -gt 0 ]; then
    matcher="$(globs2re "${globs[@]}")"
  elif [ "$old_event" = "beforeCommit" ] || [ "$tooltype" = "shell" ]; then
    matcher="$SHELL_MATCHER"
  elif [ -n "$tooltype" ]; then
    echo "FAILED $base.kiro.hook: toolTypes '$tooltype' has no known Kiro V3 tool name"; FAILURES=$((FAILURES + 1)); continue
  fi

  # Action.
  case "$action_type" in
    runCommand|command)
      cmd="$(jq -r '.then.command // .action.command // empty' "$f")"
      if [[ "$cmd" == *"\${filePath}"* ]]; then
        cmd="KR_FILE=\"\$($HELPER file_path)\"; ${cmd//\$\{filePath\}/\$\{KR_FILE\}}"
      fi
      if [ "$old_event" = "beforeCommit" ]; then
        cmd="KR_CMD=\"\$($HELPER tool_command)\"; case \"\$KR_CMD\" in *'git commit'*|*git-commit-push.sh*) $cmd ;; *) echo OK ;; esac"
      fi
      action="$(jq -n --arg c "$cmd" '{type: "command", command: $c}')"
      ;;
    askAgent|agent)
      if [ "$old_event" = "beforeCommit" ]; then
        echo "FAILED $base.kiro.hook: beforeCommit with an agent action cannot be limited to commits"; FAILURES=$((FAILURES + 1)); continue
      fi
      action="$(jq '{type: "agent", prompt: (.then.prompt // .action.prompt)}' "$f")"
      ;;
    *)
      echo "FAILED $base.kiro.hook: action type '$action_type' unknown"; FAILURES=$((FAILURES + 1)); continue
      ;;
  esac

  jq -n --slurpfile src "$f" --arg name "$(jq -r --arg b "$base" '.name // $b' "$f")" \
        --arg trigger "$trigger" --arg matcher "$matcher" --argjson action "$action" '
    ($src[0]) as $s
    | {version: "v1", hooks: [
        ({name: $name}
         + (if ($s.description // "") != "" then {description: $s.description} else {} end)
         + {trigger: $trigger}
         + (if $matcher != "" then {matcher: $matcher} else {} end)
         + {action: $action}
         + (if (($s.then.timeout // $s.action.timeout) | type) == "number" then {timeout: ($s.then.timeout // $s.action.timeout)} else {} end)
         + (if $s.enabled == false then {enabled: false} else {} end))
      ]}' > "$out"
  echo "ok     $base.kiro.hook -> $base.json ($trigger)"
  CONVERTED=$((CONVERTED + 1))
done

echo "converted=$CONVERTED failed=$FAILURES"
[ "$FAILURES" -eq 0 ]
