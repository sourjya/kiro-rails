# Native adapter compatibility: EXP-054A and EXP-055

| Field | Value |
|---|---|
| Tickets | task 56 (EXP-054A), task 57 (EXP-055) |
| Date | 2026-12-12 |
| Status | Assessment. Cells marked **unverified** must be checked in benchmark Stage 0 (T0) before any adapter relies on them. |

Evidence labels used below:

- **in repo**: Kiro Rails already uses this capability today (file cited).
- **upstream**: shown working by Ponytail's shipped adapters at `4b36f09` (MIT).
- **vendor docs**: stated in the agent's documentation; not yet exercised by Kiro Rails.
- **unverified**: plausible, not confirmed. Not to be relied on.

## 1. Principle: enforce at the most agent-independent layer

| Layer | Agent-independent? | Use for |
|---|---|---|
| Git hooks (`pre-commit`, `pre-push`) | Yes - every agent and every human | Secret scan, commit-time checks, push budget, evidence checks (EXP-055) |
| CI (hosted) | Yes | Final gate, protected branches, independent verification (EXP-055) |
| Agent rules (steering, `CLAUDE.md`, `AGENTS.md`) | Per-agent file, same text | Behaviour: E1-E7, motto, verification tiers |
| Agent lifecycle hooks | No - capability differs per agent | Observation (turn ends, handoffs), context injection for subagents |

Delivery rules (EXP-055) therefore live mainly in git hooks and CI. Efficiency
and continuity rules (EXP-054A) live in agent rules, with agent hooks used only
to observe until enforcement criteria are met.

## 2. Capability matrix

| Capability | Kiro | Claude Code | Codex | OpenCode |
|---|---|---|---|---|
| Always-on rules file | `.kiro/steering/*.md` `inclusion: always` (**in repo**) | `.claude/CLAUDE.md` (**in repo**, generated) | `AGENTS.md`, repo and `~/.codex/` (**upstream**) | `AGENTS.md` (**upstream**); extra files via `opencode.json` `instructions` (**vendor docs**) |
| Conditional rules | `fileMatch`, `manual` (**in repo**); `auto` behaviour **unverified** (R6) | Skills, commands (**in repo**) | Skills in plugin `skills/` (**upstream**) | `.opencode/command/` (**upstream**) |
| Conditional loading reliable? | **unverified** -> S7 probes | **unverified** -> S7 probes | **unverified** -> S7 probes (D2 condition) | **unverified** -> S7 probes |
| Session-start injection | n/a (steering always loaded) | `SessionStart` (**upstream**) | `SessionStart` via plugin hooks, user must trust in `/hooks` (**upstream**) | `experimental.chat.system.transform` each turn (**upstream**; experimental API, may change) |
| Subagent injection | Agents inherit steering (**in repo**) | `SubagentStart` (**upstream**) | **unverified** | Inherits `AGENTS.md` (**upstream**) |
| Prompt-submit hook | `userPromptSubmit` (**in repo**) | `UserPromptSubmit` (**upstream**) | `UserPromptSubmit` (**upstream**) | Plugin command hooks (**upstream**) |
| Pre-tool hook | `PreToolUse` in `.kiro/hooks/*.json` (**verified** live, Kiro CLI 3.10.2, 2026-12-12) | `PreToolUse` (**in repo**: `.claude/hooks/guard-bash.sh`) | **unverified** | **unverified** |
| Pre-tool hook exit 2 blocks the call | **Yes, verified** live (Kiro CLI 3.10.2, 2026-12-12, task 82): with a `command` hook on `^(execute_bash\|execute_pwsh)$` exiting 2, the shell call did not run and the agent reported "blocked by hook"; the same hook exiting 0 let it run (positive control). Trap: the blocked agent then tried another tool (`fs_write`) to reach the same goal, which only trust settings stopped. A shell-only guard does not cover other tools. | Yes, exit 2 (**vendor docs**) | **unverified** | **unverified** |
| Stop / turn-end event | `agentStop` (**in repo**: `commit-checkpoint-on-stop`) | `Stop` (**vendor docs**) | **unverified** | idle/session event **unverified** |
| Can the stop hook block? | **unverified** (in-repo use is `askAgent`, advisory) | Yes, `decision: block` with reason; `stop_hook_active` flag for loop guard (**vendor docs**) | **unverified** | **unverified** |
| Model + effort visible to telemetry | **unverified** | Model in transcript (**vendor docs**) | `turn_context` model and effort in rollout files (verified in Rails Profiler join-feasibility review) | **unverified** |
| Exporter in Kiro Rails | Source | `export-to-claude.sh` (**in repo**) | `export-to-tools.sh --codex`, dumps all steering (**in repo**) | none |

## 3. Stop-hook risk review (A7)

| Check | Kiro | Claude Code | Codex | OpenCode |
|---|---|---|---|---|
| Native event exists | yes | yes | ? | ? |
| Block semantics known | no | yes (vendor docs) | no | no |
| Loop guard | unknown | `stop_hook_active` | unknown | unknown |
| Permission boundary | `runCommand` runs with user shell rights; hook must only read the transcript and write one log line | Same; hook must never emit permission decisions | Hooks require user trust | Plugin runs in-process with OpenCode; review code |
| Observational mode possible now | yes (`askAgent` off, `runCommand` logging) | yes (exit 0, no decision) | if event exists | if event exists |
| Enforcement eligible | not before block semantics verified | after Stage 1 false-positive measurement | not before event verified | not before event verified |

## 4. Delivery governance (EXP-055) per agent

| Need | Mechanism | Agent-specific part |
|---|---|---|
| Commit frequently | Git `pre-commit` (secret scan, staged-file checks) | None |
| Push budget, evidence check | Git `pre-push` | None |
| No direct push to protected branches | Branch protection + `pre-push` | Claude `PreToolUse` guard may also deny (**in repo** pattern) |
| Verification tier selection (V0-V4) | Script reading the diff; rule text in steering | Exported to each agent's rules file |
| Deploy authorization | CI environments with required reviewers | None |

## 5. Stage 0 verification tasks (T0)

1. Codex: does a stop/turn-end hook event exist; can it block; what input does it get.
2. OpenCode: which plugin event fires at turn end; can it inject a follow-up.
3. Kiro: can an `agentStop` hook with `runCommand` block or only advise; does `auto` inclusion load.
4. Claude Code: confirm `Stop` block semantics and `stop_hook_active` on the installed CLI version.
5. All four: run S7 probes on fixtures to see whether conditional rules load.

Each result is recorded here with the agent version and date, and moves the cell
from **unverified** to **verified** or **absent**.
