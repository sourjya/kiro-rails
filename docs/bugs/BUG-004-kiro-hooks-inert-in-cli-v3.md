# BUG-004: Kiro Rails hooks do not run in Kiro CLI V3

## Metadata

| Field | Value |
|-------|-------|
| **ID** | BUG-004 |
| **Ticket** | task 80 (found in task 61) |
| **Severity** | High |
| **Status** | FIXED (pending merge) |
| **Fixed** | 2026-12-12 |
| **Category** | Agent adapter / enforcement |
| **Files** | `.kiro/hooks/*.kiro.hook` (31), `scripts/export-to-claude.sh`, `scripts/governance-inventory.sh`, `install.sh`, `install.ps1`, `README.md` |
| **Reported** | 2026-12-12 |
| **Branch** | `fix/bug-004-kiro-hooks-v3-format` |

## Problem

Live check, 2026-12-12 14:47 +07, kiro-cli 3.10.2 (V3), throwaway workspace,
one non-interactive session (`qwen3-coder-next`, exit 0). Each hook touched a
marker file:

| Hook | Format | Fired |
|---|---|---|
| `new-start.json`, trigger `SessionStart` | current (`.json`, `trigger`/`action`) | yes |
| `new-stop.json`, trigger `Stop` | current | yes |
| `legacy-prompt.kiro.hook`, `when: userPromptSubmit` | Kiro Rails' format | **no** |
| `legacy-stop.kiro.hook`, `when: agentStop` | Kiro Rails' format | **no** |

All 31 Kiro Rails hooks use the `.kiro.hook` file format, so none of the
enforcement Kiro Rails describes for Kiro (security tier 1, focus guard,
commit checkpoint on stop, export freshness, ...) runs in Kiro CLI V3. Claude Code
users are not affected (hooks are exported to `.claude/settings.json`).
Kiro IDE was not tested.

## Root Cause

Kiro changed its hook storage format (`.kiro/hooks/<id>.json`, introduced in IDE
1.0 and CLI V3). Kiro Rails had no record of agent versions or formats and no
test against the running agent, so the change went unnoticed (see task 79).

## What the installed engine accepts (read from the local Kiro agent server, kas 3.8.2)

- **File:** `.kiro/hooks/<id>.json`:
  `{"version": "v1", "hooks": [{"name", "trigger", "matcher"?, "action": {"type", ...}}]}`
- **Triggers:** `SessionStart`, `SessionEnd`, `UserPromptSubmit`, `Stop`,
  `SubagentStop`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `PreCompact`,
  `PostCompact`, `PostFileSave`, `PostFileCreate`, `PostFileDelete`,
  `PreTaskExec`, `PostTaskExec`, `Manual`. Old names are accepted aliases:
  `agentStop`→`Stop`, `userPromptSubmit`/`promptSubmit`→`UserPromptSubmit`,
  `fileEdited`→`PostFileSave`, `fileCreated`, `fileDeleted`, `preToolUse`,
  `postToolUse`, `preTaskExecution`→`PreTaskExec`, `userTriggered`→`Manual`.
  **No alias** for `beforeCommit` or `fileEdit`.
- **Actions:** `command` (alias `runCommand`) runs a shell command that gets JSON on
  standard input; `agent` (alias `askAgent`) appends a static prompt to the context.
- **Matcher:** optional **regex**, tested against the tool name (`PreToolUse`,
  `PostToolUse`) or the file path (file triggers). Shell tools are
  `execute_bash` / `execute_pwsh`.
- **File path:** sent on standard input as `file_path`; `${filePath}` is **not**
  substituted.

## Mapping for the 31 hooks

| Today | Count | Becomes | Work needed |
|---|---|---|---|
| `fileEdited` + glob `patterns` | 17 | `PostFileSave` + regex `matcher` | Glob → regex conversion |
| `fileEdit` + `filePattern` (bug-scribe) | 2 | `PostFileSave` + regex | Same; no alias exists |
| `userPromptSubmit` | 7 | `UserPromptSubmit` | Direct |
| `preToolUse` / `postToolUse` + `toolTypes: shell` | 4 | `PreToolUse` / `PostToolUse` + matcher `^(execute_bash\|execute_pwsh)$` | Direct |
| `agentStop` | 2 | `Stop` | Direct |
| `preTaskExecution` | 1 | `PreTaskExec` | Direct |
| `beforeCommit` | 2 | `PreToolUse` + shell matcher; command reads stdin and acts only on `git commit` | Wrapper |
| `runCommand` using `${filePath}` | 9 | `command` reading `file_path` from stdin | Small shared helper, no new dependency |
| `askAgent` | 9 | `agent` | Direct (prompt text unchanged) |
| `timeout` | 8 | to confirm in the schema | Check |

## Plan (tasks)

1. [x] Decisions D1-D3 below - approved 2026-12-12 ("Approve D1, D2 and D3 as recommended").
2. [x] Probe, one cheap session (14:53 +07, all confirmed - see task 80): does `PostFileSave` fire on agent file writes in
   the CLI, does the shell matcher match, does an `agent` action inject its prompt,
   is `file_path` on stdin. Without this, 19 of the 31 hooks are converted blind.
3. [x] RED tests: generated/converted hook files validate against the schema;
   glob→regex conversion cases; `file_path` helper; `beforeCommit` wrapper fires
   only on `git commit`.
4. [x] Converter (single source of truth, per D1), helper `scripts/lib/hook-input.sh`.
5. [x] `export-to-claude.sh` and `governance-inventory.sh` read the new format.
6. [x] `install.sh` / `install.ps1` install the new files (and handle old ones per D2).
7. [ ] Live re-check of the 31 converted hooks in Kiro: not run (would need another paid session; the probe covered every trigger/action/matcher kind used).
8. [x] README "Automated Hooks", changelog, task 79 capability registry entry.

## Decisions needed

| # | Question | Recommendation | Why |
|---|---|---|---|
| D1 | Source of truth | Move the source to the new `.json` format; generate nothing for Kiro | One format, the one Kiro reads; exporters read it |
| D2 | Old `.kiro.hook` files | Remove them (31 `git rm`, each named in the commit), and have the installer offer to remove old copies in user projects | If both formats stay, a Kiro version that reads both could run every hook twice; Kiro IDE 0.x users are the only ones who need the old files |
| D3 | Probe session (task 2) | Approve one session on `qwen3-coder-next` (0.05x credits) | Confirms file-save and agent-action behaviour before converting 19 hooks |

## Solution

- 31 hooks converted by `scripts/migrate-kiro-hooks.sh` into `.kiro/hooks/<id>.json`;
  the 31 `.kiro.hook` files removed with one `git rm` each (D1, D2).
- `scripts/lib/hook-input.sh` reads `file_path` / `tool_input.command` from the event
  JSON (Kiro and Claude shapes; jq or python3).
- `export-to-claude.sh` reads the `.json` hooks; leftover `.kiro.hook` files are
  reported, not exported.
- `governance-inventory.sh` reads both formats.
- `install.sh` / `install.ps1`: ship all 31 `.json` hooks, the scripts and `scripts/lib`
  files the hooks call, and `migrate-kiro-hooks.sh`; on upgrade, offer to remove the old
  `.kiro.hook` copies (interactive) or print the command.
- README hook section and export table updated.

## Variant search

| Location | Finding | Action |
|---|---|---|
| `.claude/settings.json` (Claude export) | 9 hooks passed `${filePath}`, which Claude never fills: they ran on an empty path. File hooks ignored their patterns and ran on every edit | Fixed: path read from stdin, matcher applied |
| Claude export | 3 bug-scribe hooks were dropped as untranslatable | Now exported (PostToolUse / PreToolUse) |
| `install.sh`, `install.ps1` | Shipped 21 of 31 hooks and 7 scripts; hooks call 13 scripts + 3 lib files | Fixed; contract test `test_install_manifest.sh` |
| `.kiro/hooks` beforeCommit (2) | No commit event in Kiro V3 | Emulated: PreToolUse on the shell tool, runs only for commits |
| `export-to-claude.sh` shellcheck | 10 findings | Pre-existing on main (identical); not changed |

## Regression Tests

| Test file | Tests | Notes |
|---|---|---|
| `tests/unit/test_hook_input.sh` | 7 | Kiro and Claude payloads, missing field, invalid JSON, no-jq fallback |
| `tests/unit/test_migrate_kiro_hooks.sh` | 12 | Schema, trigger mapping, glob->regex, generated commands executed with event JSON, beforeCommit filter, enabled/timeout |
| `tests/unit/test_export_to_claude_hooks.sh` | 8 | Generated Claude commands executed with Claude payloads; legacy files reported |
| `tests/unit/test_install_manifest.sh` | 7 | Both installers ship every hook and every script/lib the hooks need |
| `tests/unit/test_governance_inventory.sh` | +1 (19) | `.json` hooks listed |

All new tests were seen failing first (logs/*-red.log). Two BUG-002 tests now read the
hook command from the `.json` file instead of the deleted `.kiro.hook` file; their
assertions are unchanged.
