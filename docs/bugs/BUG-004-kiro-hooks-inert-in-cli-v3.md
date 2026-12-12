# BUG-004: Kiro Rails hooks do not run in Kiro CLI V3

## Metadata

| Field | Value |
|-------|-------|
| **ID** | BUG-004 |
| **Ticket** | KRL-80 (found in KRL-61) |
| **Severity** | High |
| **Status** | OPEN - plan written, decisions pending |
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
test against the running agent, so the change went unnoticed (see KRL-79).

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

1. [ ] Decisions D1-D3 below (operator).
2. [ ] Probe, one cheap session: does `PostFileSave` fire on agent file writes in
   the CLI, does the shell matcher match, does an `agent` action inject its prompt,
   is `file_path` on stdin. Without this, 19 of the 31 hooks are converted blind.
3. [ ] RED tests: generated/converted hook files validate against the schema;
   glob→regex conversion cases; `file_path` helper; `beforeCommit` wrapper fires
   only on `git commit`.
4. [ ] Converter (single source of truth, per D1), helper `scripts/lib/hook-input.sh`.
5. [ ] `export-to-claude.sh` and `governance-inventory.sh` read the new format.
6. [ ] `install.sh` / `install.ps1` install the new files (and handle old ones per D2).
7. [ ] Live re-check: all 31 converted hooks load; sample of each trigger fires.
8. [ ] README "Automated Hooks", changelog, KRL-79 capability registry entry.

## Decisions needed

| # | Question | Recommendation | Why |
|---|---|---|---|
| D1 | Source of truth | Move the source to the new `.json` format; generate nothing for Kiro | One format, the one Kiro reads; exporters read it |
| D2 | Old `.kiro.hook` files | Remove them (31 `git rm`, each named in the commit), and have the installer offer to remove old copies in user projects | If both formats stay, a Kiro version that reads both could run every hook twice; Kiro IDE 0.x users are the only ones who need the old files |
| D3 | Probe session (task 2) | Approve one session on `qwen3-coder-next` (0.05x credits) | Confirms file-save and agent-action behaviour before converting 19 hooks |

## Regression Tests

To be written in task 3.
