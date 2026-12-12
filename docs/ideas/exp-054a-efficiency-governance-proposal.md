# EXP-054A: Efficiency Governance for Kiro Rails (Ponytail gap analysis)

| Field | Value |
|---|---|
| Research program | KR-R01 |
| Experiment | EXP-054A |
| Ticket | KRL-56 |
| Status | Proposal - no implementation until approved |
| Date | 2026-12-12 |
| Upstream reviewed | [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail) at commit `4b36f09c2754e7663f93afe1ee8b79b684e59356` (v5.4.0, MIT) |
| Benchmark plan | [docs/testing/exp-054a-benchmark-plan.md](../testing/exp-054a-benchmark-plan.md) |
| Related | R6 steering diet, R9 rails-bench, R3 polarity audit in [kiro-rails-improvement-recommendations-2026-07.md](../references/kiro-rails-improvement-recommendations-2026-07.md) |

---

## 1. Summary

Ponytail is one prompt (a decision ladder for the smallest complete change, plus a
"what I skipped / what is risky" reply footer) loaded into about 20 agents through
thin adapters, and backed by a careful agentic benchmark.

Kiro Rails already covers most of Ponytail's **code-size** principles, in scattered
form. It does not cover the **process-efficiency** side at all: context budget,
tool-call discipline, turn-end contract, stop conditions, or human handoff. Those
gaps are where the observed Sol Medium failures live.

Proposal: one new, small, always-on steering file (`efficiency-governance.md`,
target <= 600 words, written as constraints), one continuity Stop hook per agent,
amendments to two existing rules instead of restating them, and telemetry routed
into Agent Usage and Rails Profiler. Ponytail's levels, review/audit skills, and
band are **not** imported: they conflict with mandatory gates or duplicate
existing tools.

---

## 2. What upstream Ponytail is (evidence read)

| Component | Files | Role |
|---|---|---|
| Canonical skill | `skills/ponytail/SKILL.md` (52 lines) | Runtime source of truth. Ladder, rules, "never cut" list, three levels (lite / full / ultra). |
| Compact rule set | `AGENTS.md` | Same body without levels, for instruction-only hosts. |
| Kiro adapter | `.kiro/steering/ponytail.md` | `inclusion: always`; byte-identical body to `AGENTS.md`. Instruction tier only: no hooks, no commands, no levels. |
| Claude Code adapter | `.claude-plugin/plugin.json`, `hooks/claude-codex-hooks.json` | `SessionStart` (startup/resume/clear/compact) injects the skill, `SubagentStart` re-injects for subagents, `UserPromptSubmit` tracks `/ponytail <level>`. Optional "band" (cost, tokens, reuse %, tests) and local CSV ledger, optional webhook. |
| Codex adapter | `.codex-plugin/plugin.json` | Same hook map and `skills/`; user must trust the hooks in `/hooks`. |
| OpenCode adapter | `.opencode/plugins/ponytail.mjs`, `.opencode/command/*.md` | Server plugin injects the ruleset each turn via `experimental.chat.system.transform`; persists level in `~/.config/opencode/.ponytail-active`. |
| Drift control | `scripts/check-rule-copies.js` | CI test: every copied rule file must equal `AGENTS.md`. |
| Other skills | `ponytail-review`, `-audit`, `-debt`, `-gain`, `-help`, `-task-to-pr` | Diff review, repo audit, `shortcut:` ledger, scoreboard, PR loop. |
| License | `LICENSE` | MIT, Copyright (c) 2026 DietrichGebert. |

### 2.1 Benchmark methodology (worth reusing)

From `benchmarks/agentic/README.md` and `results/2026-10-07-agentic.md`:

- **Unit:** one headless agent session per task, in a fresh workspace, same agent with and without the skill. Baseline is the real agent, not a bare model.
- **39 tasks:** 12 feature tickets on a pinned real repo (`full-stack-fastapi-template@cd83fc1`), 18 surgical tasks with **hidden deterministic checks** (security, data loss, caller reach), 9 open "build me / show me" tasks.
- **Instruments are self-tested** before any spend: each check ships a good and a bad reference.
- **LLM judges** (over-engineering, completeness) run at fixed model and temperature, with a self-test that must rank references correctly.
- **Mutation testing** of the agent's own tests (injected bugs caught).
- **Stats:** per-task median of 5 runs, arm/baseline ratio, geometric mean across tasks with 95% bootstrap CI; sign test for "better on X of Y".
- **Isolation lessons:** an earlier run was invalid because the plugin's `SessionStart` hook fired in every arm and the repo's own `AGENTS.md`, `CLAUDE.md` and user memory leaked in. Fixed with per-arm plugin dirs, `--setting-sources project,local`, `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`, and workspaces outside any git repo.
- **Known limits (upstream's own):** Bash disabled in every arm, so it measures code written, not debugging or verification. Claude Code only. Independent replications found higher tool-call and token cost on large completion-forced agentic tasks (upstream issue #121).

Headline upstream result (Opus 5.5, n=5): -53% LOC, -45% output tokens, -26% cost,
-41% time vs no skill; hidden checks 97% vs 96%. These are upstream claims, not
reproduced here (evidence class `self_reported` until EXP-054A replicates them).

---

## 3. Gap analysis

### 3.1 Already covered by Kiro Rails

| Ponytail principle | Kiro Rails rule | Gap |
|---|---|---|
| Smallest change that fully solves the task | `change-discipline.md` Change Scope #1 "Minimal changes" | None in intent. No ordered decision procedure. |
| Already in this codebase -> use it | `reusable-architecture.md` "Search before building" | None. |
| Never add a dependency for a few lines | `change-discipline.md` Dependency Minimalism; `agent-boundaries.md` Never #6 | None. |
| No features nobody asked for | Change Scope #2-#4 "Scope creep is a bug" | None. |
| Don't over-engineer / premature abstraction | `reusable-architecture.md` "When NOT to Make Something Reusable" | Partial: framed around reuse only. |
| Bug fix: grep every caller, fix root cause once | Bug workflow step 4 "Variant search"; Fix Depth "Root cause" | None. |
| Moved code keeps validation and error handling | Error Handling Standards; Copy-Paste Verification | None. |
| Never cut security, data-loss handling, a11y | Security & Credentials; review prompts; themed dialogs / a11y rules | None. |
| Repeated shell work -> script | `project-conventions.md` "Minimize shell calls" | Partial (see 3.2 E4). |
| Say what was not verified | `frontend-patterns.md` Completion Verification #2, #4 | Partial: scoped to UI work only. |

### 3.2 Missing from Kiro Rails

| # | Principle | Evidence of gap |
|---|---|---|
| E1 | **Ordered lean ladder**: need -> codebase -> stdlib/platform -> installed dependency -> one clear line -> minimum code. | Kiro Rails states the outcomes, not the order. Agents pick "write it" before "does the platform already do it". |
| E2 | **Scope map before writing**: list every place the change must reach (callers, tests, fixtures, config, exports). | Only exists for bug fixes (variant search). Not for features or renames. |
| E3 | **Context efficiency**: read the excerpt you need, do not re-read unchanged files, filter output at source, load manual steering on demand. | No rule. R6 measured ~13k words always-on (about 17-18k tokens) and is still a recommendation. `export-to-tools.sh --codex` concatenates **all** steering into `AGENTS.md`, ignoring inclusion modes. |
| E4 | **Tool-call efficiency**: batch independent calls, no polling loops, no re-running a passing check to "be sure", no read-after-write to confirm an edit. | Only "minimize shell calls" (3+ repeats -> script). |
| E5 | **Concise, actionable reply contract**: fixed status block; one footer with "not verified" and "risk". | No communication rule in Kiro Rails at all. Exists only in the operator's private global files, which other users of Kiro Rails do not have. |
| E6 | **Workflow continuity**: a closed list of legitimate stop reasons; never end a turn on a bare tool call; never ask to reconfirm an authorized plan. | `agent-boundaries.md` Always #6 "stop and ask on a genuine ambiguity" with no definition of "genuine". Nothing says when **not** to stop. |
| E7 | **Human handoff schema**: who, where (terminal / account / repo / URL), exact command, expected output, how to verify, what to send back, what the agent does next. | No rule. |
| E8 | **Efficiency telemetry**: tokens, tool calls, reuse %, diff size, premature stops, handoff completeness. | None in Kiro Rails. Agent Usage and Rails Profiler collect some inputs (section 7). |

### 3.3 Conflicts with Kiro Rails governance

Kiro Rails wins every conflict below. The proposal imports nothing that lowers a gate.

| # | Ponytail says | Kiro Rails says | Resolution |
|---|---|---|---|
| C1 | "One small test or an assert self-check" for non-trivial logic; trivial changes need none. | TDD RED first, positive **and** negative tests, 80% new-code coverage, regression tests named after bugs. | **Do not import.** Ponytail's test rule is weaker. Keep Kiro Rails TDD. Ponytail's mutation-testing idea is reused only as a benchmark instrument. |
| C2 | "No abstraction, wrapper, type conversion, option, config ... nobody asked for." | Infrastructure Abstraction is MANDATORY (every external dependency behind an interface); ZERO embedded literals (constants modules). | Ladder applies to **unrequested** abstraction only. Mandated adapters and constants are "asked for" by governance. State this in one sentence in the new module. |
| C3 | "Comment only the why, in one line." | Code Commenting Standards: docstrings on every module, class, method, property. | **Do not import.** Commenting cost becomes a benchmark ablation (does it pay for itself?), not a rule change. |
| C4 | `shortcut: <limit>, <when to upgrade>` comments, harvested by `/ponytail-debt`. | Deferred work must trace to a ticket; `TODO(ticket)` convention; no ad-hoc work. | Adopt the marker only with a ticket: `shortcut(KRL-123): <limit>, <upgrade trigger>`. No separate debt ledger; tickets are the ledger. |
| C5 | Levels `lite` / `full` / `ultra` / `off`, switchable per session. | "No step is optional." A standing grant never lowers the bar. | **Do not import levels.** One behaviour, always on. A "lite" switch is a gate-lowering knob. |
| C6 | Reply ends with "one or two lines". | Definition of Done, Knowledge Linkback, evidence requirements (quote CI run IDs, test counts). | Keep the footer as a **required element**, not a length cap. Evidence lines are never cut for brevity. |
| C7 | Benchmark disables Bash. | Verification is mandatory; agents must run tests. | Our benchmark enables tools and **measures** verification. |
| C8 | `/ponytail-review`, `/ponytail-audit`, `/ponytail-task-to-pr`. | 17 review prompts, `ship-pr` flow, review policy tiers. | **Do not import** (duplication). Feed two good ideas into existing prompts later: "read code outside the diff that the change touches" and "what happens if we skip this fix". Separate ticket. |
| C9 | Band + local CSV ledger + optional webhook. | Agent Usage and Rails Profiler own usage and attribution (ADR-001 there: no duplicate collectors or stores). | **Do not import.** Reuse Ponytail's metric definitions (reuse %) with attribution. |
| C10 | `ultra`: push back on the request before building. | Scope discipline; stop and ask on conflict. | Compatible in spirit. Covered by E1 step 1 ("does it need to exist? name what you skipped"). |

Internal Kiro Rails tension found during the review (not from Ponytail):
`agent-boundaries.md` Always #6 ("stop and ask on genuine ambiguity") versus the
operator's unattended rule ("never idle, never poll, never ask"). Neither defines
the boundary, so a medium-effort model resolves it toward stopping. E6 fixes this
by defining the closed list once and pointing Always #6 at it.

---

## 4. Premature interruption and missing handoff (Sol Medium)

**Observation (operator-reported, evidence class `self_reported`):** with Codex
model `gpt-6.2-sol` at effort `medium`, sessions (a) end the turn mid-task, often
right after a tool call, with no status; (b) stop to ask for confirmation of steps
already authorized; (c) hand a step to the human without enough detail to act on it.
No transcripts were attached to this analysis. The benchmark plan collects them
(section 5 of the plan) before any claim of cause.

**Governance causes in Kiro Rails (hypotheses, to be tested):**

1. Stop conditions are undefined ("genuine ambiguity"), so the model's own
   uncertainty becomes a stop.
2. No turn-end contract, so a turn can end on any token, including after a tool call.
3. No handoff schema, so "please run this" passes as a handoff.
4. Codex reads `AGENTS.md`, which `export-to-tools.sh --codex` fills with **all**
   steering (about 17.9k words across 22 files), including manual-only rubrics.
   Long, mostly procedural context plausibly lowers adherence at medium effort.
   This is a hypothesis; arm A2 vs A3 in the plan tests it.

**Controls proposed:**

| Control | Mechanism | Layer |
|---|---|---|
| Closed stop list (B1-B6) | Steering text in E6; `agent-boundaries.md` Always #6 amended to cite it | Prompt |
| Turn-end contract | Every final message carries the status block (E5) | Prompt |
| Continuity Stop hook | On agent stop: if the last message has no status block, or says work remains with no B-class blocker named, block the stop once and re-prompt (loop-guarded) | Deterministic hook where the agent supports it |
| Handoff schema | E7 fields; hook checks that "Need from you: yes" carries every field | Prompt + hook |
| Tiered Codex `AGENTS.md` | Export only `always` steering plus the new module; manual files become skills | Exporter change |

---

## 5. Proposed module: `efficiency-governance.md`

Design constraints:

- **One file, <= 600 words, `inclusion: always`.** Written as constraints and
  closed lists (R3 polarity finding: negative constraints carry the benefit).
- **No restating.** Where a rule exists, the module points to it by file and
  heading. It never repeats its text.
- **Agent-independent.** No tool names. "Batch independent calls" not
  "use parallel tool_use blocks". Adapters add agent-specific detail.
- **Precedence line at the top:** "If anything here conflicts with TDD, security,
  review, verification or evidence rules, those rules win."

### 5.1 Sections and ownership

| Section | New rule content (summary) | Points to (not repeated) | Enforcement |
|---|---|---|---|
| E1 Lean implementation | Ordered ladder; name what you skipped; mandated adapters/constants count as asked-for (C2) | `change-discipline.md` Change Scope; `reusable-architecture.md` | Prompt; `review-code-maintainability` gains a ladder check (later ticket) |
| E2 Dependency reuse | Ladder steps 3-4 decide before `add`; justification line names the rung that failed | `change-discipline.md` Dependency Minimalism | Prompt; existing `package-manifest-verify` hook |
| E2b Scope map | Before editing: list callers, tests, fixtures, config, exports the change reaches | Bug workflow variant search | Prompt |
| E3 Context efficiency | Read excerpts; no re-read of an unchanged file; filter output at source; load manual rubrics only when the task needs them; no pasting full logs into the reply | R6 steering budget | Telemetry (re-reads, bytes read) |
| E4 Tool-call efficiency | Batch independent calls; no polling, use the agent's wait/notify mechanism; never re-run a passing check without a code change; no read-back after a successful edit; 3+ identical calls -> script | `project-conventions.md` Minimize shell calls | Telemetry (duplicate-call rate) |
| E5 Communication | Final message = answer + status block: **Done (verified)**, **Remaining**, **Next + owner**, **Need from you now: yes/no**, **Not verified / risk**. No preamble, no narration of tool use. Evidence (run IDs, counts) is never cut for length. | DoD; Knowledge Linkback; UI "say what you could not verify" | Stop hook checks the block exists |
| E6 Continuity | Stop only for B1 credential/consent only a human has, B2 spend beyond approval, B3 irreversible or destructive action, B4 external service down and not yours to start, B5 ambiguity whose wrong answer corrupts data or contradicts the user, B6 the user said they decide. Anything else: pick the documented default, say so, continue. Never end a turn on a tool call. | `agent-boundaries.md` Always #6 (amended to cite B1-B6) | Stop hook |
| E7 Handoff | When B1-B6 fires: who acts; where (terminal, account, repo, URL); exact copyable command or click path; expected output; how to verify; what to send back; what the agent does next; deadline if any. Never ask for secret values in chat. | - | Stop hook field check |

### 5.2 Draft text (indicative, for review only)

The E1 ladder below is adapted from Ponytail `skills/ponytail/SKILL.md`
(MIT, Copyright (c) 2026 DietrichGebert, commit `4b36f09`). Final wording is set
in implementation and keeps this notice.

```markdown
---
inclusion: always
description: Efficiency governance - lean change, context and tool economy, reply contract, continuity, handoff. Gates elsewhere always win.
---
# Efficiency Governance

Precedence: TDD, security, review, verification and evidence rules win over anything here.

## E1 Lean change (ladder adapted from Ponytail, MIT, (c) 2026 DietrichGebert)
Before writing code, stop at the first rung that fully works:
1. Not needed -> skip it and name it in one line.
2. Exists in this codebase -> use it as the surrounding code does.
3. Standard library or platform feature -> use it (a house component beats a native one).
4. Installed dependency -> use it. Never add one for a few lines.
5. Otherwise the minimum code that works.
Mandated adapters, constants and docstrings are required, not optional extras.
Before editing, list every place the change must reach: callers, tests, fixtures, config, exports.
...
```

---

## 6. Native adapter mapping

Single source stays `.kiro/steering/`. Adapters are generated, never hand-edited,
and a drift test (pattern from Ponytail `check-rule-copies.js`, already present in
Kiro Rails as `check-claude-fresh.sh`) covers every target.

| Concern | Kiro | Claude Code | Codex | OpenCode |
|---|---|---|---|---|
| Always-on rules | `.kiro/steering/efficiency-governance.md`, `inclusion: always` | Folded into `.claude/CLAUDE.md` by `export-to-claude.sh` (no new code path) | `AGENTS.md` from `export-to-tools.sh --codex`, **changed to export only `always` files** | `AGENTS.md` (OpenCode reads it natively); optional `opencode.json` `instructions: [...]` for extra files |
| On-demand material | `inclusion: manual` / `fileMatch` | `.claude/skills/`, `.claude/commands/` | Skills directory (Codex plugin `skills/` per Ponytail manifest) | `.opencode/command/*.md`, `.opencode/agent/` |
| Continuity check | `agentStop` hook (same mechanism as `commit-checkpoint-on-stop`) | `Stop` hook script; uses `stop_hook_active` to block at most once | Lifecycle hooks exist (`SessionStart`, `UserPromptSubmit` per Ponytail's verified manifest). **A Stop-equivalent event is unverified** -> verify in plan task T0; fallback is prompt-only plus telemetry | Server plugin; candidate event `session.idle` **unverified** -> verify in T0; fallback prompt-only |
| Subagents | Kiro agents inherit steering | `SubagentStart` hook re-injects module (Ponytail pattern) | Inherits `AGENTS.md` | Inherits `AGENTS.md` |
| Exporter today | Source | `export-to-claude.sh` (exists) | `export-to-tools.sh --codex` (exists, dumps all steering) | **None** - new `--opencode` target |
| Telemetry source | Kiro CLI session data (Agent Usage collector) | `~/.claude/projects/*.jsonl` | Codex rollout files (Agent Usage Codex collector) | OpenCode session storage (Agent Usage collector) |

"Unverified" cells are deliberate: they are checked in benchmark task T0 before
any adapter is written. No adapter claims a capability not yet demonstrated.

---

## 7. Telemetry integration

No new collector or store (Rails Profiler ADR-001; Agent Usage ADR-001). Agent
Usage supplies raw usage; Rails Profiler stores events with evidence classes and
links them to commits and verification.

| Metric | Definition | Source | Evidence class |
|---|---|---|---|
| Input / output / cached tokens, by model and effort | Per session | Agent Usage (collector issue #39 split) | `directly_observed` |
| Turns, wall time, cost | Per session | Agent Usage | `directly_observed` |
| Tool calls total, by kind | Count of tool invocations | Transcript parse (new Rails Profiler `tool_activity` event) | `directly_observed` |
| Duplicate-call rate | Identical call (same tool + args) with no intervening write / total calls | Same | `directly_observed` |
| Re-read rate | Read of a file unchanged since last read / reads | Same | `directly_observed` |
| Resident instruction tokens | Tokens of always-on rules per agent | Static, from R6 `steering-budget` | `runtime_verified` |
| Source diff size | Added/removed lines excluding tests; files touched; dependencies added | git | `runtime_verified` |
| Reuse % | Calls in added code to pre-existing definitions / (those + new definitions); null below 3 (definition adapted from Ponytail `hooks/band/metrics.ts`, MIT) | git + AST/grep | `corroborated` |
| TDD evidence | A failing test run observed before the green run, same test IDs | Rails Profiler verification link (M3) | `runtime_verified` |
| Premature stop | Turn ended with work remaining and no B1-B6 class named, or ended on a tool call | Stop-hook log + transcript | `directly_observed` |
| Human nudges | Operator messages that only say continue / and? / next | Transcript | `correlated` |
| Handoff completeness | Fields present out of 8 (E7) | Stop-hook log | `directly_observed` |
| Reply length | Words in final message | Transcript | `directly_observed` |

Rails Profiler M4 already plans model, effort, review and human-step events; the
three new kinds (`tool_activity`, `turn_end` with stop class, `handoff`) extend
that milestone rather than adding one. Attribution rule from Agent Usage ADR-001
holds: when sessions overlap, per-task quota share stays `null`.

Handoff to Rails Profiler and Agent Usage owners is a patch + ticket in their own
repos, filed after approval; this repo does not write there.

---

## 8. Attribution and licensing

- Ponytail and Kiro Rails are both MIT. Reuse is permitted with the copyright and
  permission notice kept in "all copies or substantial portions".
- **Reused (adapted):** the E1 ladder text, the reuse % definition, benchmark
  method elements (instrument self-tests, isolation flags, statistics), and any
  benchmark tasks we copy.
- **Plan:** add `THIRD_PARTY_NOTICES.md` at repo root with Ponytail's full MIT
  notice and the pinned commit; one-line attribution in the steering file header
  and in each generated adapter; copied benchmark tasks keep their notice in the
  bench directory. The pinned template repo (`fastapi/full-stack-fastapi-template`)
  is MIT and gets the same treatment if used.
- **Not reused:** name, logo, persona, branding, band UI. Kiro Rails does not
  present itself as Ponytail or as endorsed by it.
- `install.sh` / `install.ps1` must ship `THIRD_PARTY_NOTICES.md` wherever they
  install the module (package-manifest rule).

---

## 9. Implementation outline (after approval only)

Each task: ticket, branch, RED test first, exporter freshness gate, changelog.

1. T0 capability verification (Codex Stop-equivalent, OpenCode idle event) - recorded, no code.
2. Steering file + frontmatter lint pass + word-budget test (<= 600 words).
3. Amend `agent-boundaries.md` Always #6 to cite B1-B6 (one line).
4. Continuity hook: Kiro `agentStop`; Claude `Stop` (bats tests with fake transcripts: missing block -> block once; complete block -> allow; `stop_hook_active` -> allow).
5. `export-to-tools.sh`: tiered `--codex`; new `--opencode`; drift tests.
6. `THIRD_PARTY_NOTICES.md` + installer manifest check.
7. Telemetry handoff patches to Agent Usage and Rails Profiler (separate repos, separate tickets).
8. Release only after the benchmark shows non-inferiority on quality gates.

---

## 10. Decisions needed from the operator

| # | Decision | Recommendation | Why |
|---|---|---|---|
| D1 | Approve the module scope (E1-E7) and the "do not import" list (C1, C3, C5, C8, C9) | Approve | Keeps every gate; adds only what is missing |
| D2 | Tier Codex `AGENTS.md` to always-on files only | Approve, behind the benchmark result | Biggest context saving; tests the Sol hypothesis |
| D3 | Benchmark budget (session counts in the plan) | Approve pilot first | Pilot is small; main run sized after pilot |
| D4 | Supply 5+ Sol Medium transcripts or approve automatic extraction from local Codex rollout files | Approve extraction | Turns the observation into evidence |
