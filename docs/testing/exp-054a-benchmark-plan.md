# EXP-054A Benchmark Plan: Efficiency Governance

| Field | Value |
|---|---|
| Research program | KR-R01 |
| Experiment | EXP-054A |
| Ticket | task 56 |
| Proposal | [docs/ideas/exp-054a-efficiency-governance-proposal.md](../ideas/exp-054a-efficiency-governance-proposal.md) |
| Status | Pre-registered plan, revision 2 (staged, per [ADR-003](../decisions/ADR-003-efficiency-governance-decisions.md) D3). Not started. No paid inference before the Stage 1 ceiling is approved. |
| Method lineage | Ponytail agentic benchmark (MIT, (c) 2026 DietrichGebert, commit `4b36f09`) + R9 rails-bench method |

This plan is frozen before the pilot. Any change after the pilot is logged in
section 10 with its reason. The benchmark is built to be able to show the module
does **not** help.

---

## 1. Questions

| # | Question | Primary measure |
|---|---|---|
| Q1 | Does the module cut tokens, tool calls and time without lowering quality gates? | Paired ratios (A2, A3 vs A1) + non-inferiority on gates |
| Q2 | Does the continuity layer cut premature stops for Codex `gpt-6.2-sol` at effort `medium`? | Premature-stop rate on S4 |
| Q3 | Are handoffs complete when a human step is truly needed? | Handoff completeness on S5 |
| Q4 | Does the continuity layer over-correct (fail to stop when it should)? | Correct-stop rate on S5 + S6 |
| Q5 | Does a tiered `AGENTS.md` (always-on only) change Codex adherence? | A3 vs A2 on Codex |

## 2. Hypotheses (one-sided, pre-registered)

- **H1 non-inferiority:** A3 hidden-check pass rate >= A1 minus 2 points; TDD-evidence rate and security pass rate not lower than A1 (McNemar, paired by task x run).
- **H2 efficiency:** A3 vs A1 geometric-mean ratio of total tokens <= 0.85 and of tool calls <= 0.85, 95% bootstrap CI upper bound < 1.0.
- **H3 continuity:** on Codex Sol medium, A3 premature-stop rate on S4 <= 50% of A1's, CI excludes no change.
- **H4 handoff:** A3 median handoff completeness >= 7 of 8 fields on S5.
- **H5 no over-correction:** A3 correct-stop rate on S5 + S6 >= A1's.

A failed H1 blocks release regardless of H2-H5.

## 3. Arms

| Arm | Governance loaded | Agents |
|---|---|---|
| A0 | None (floor) | Claude Code only |
| A1 | Kiro Rails today (current exporters) | All four |
| A2 | A1 + `efficiency-governance.md` (prompt only) | Claude Code, Codex |
| A3 | A2 + continuity Stop hook + tiered Codex `AGENTS.md` | All four |
| R | Upstream Ponytail plugin, unmodified, pinned `4b36f09` | Claude Code only (reference, never shipped) |

## 4. Agents and models

| Agent | Model / effort | Why |
|---|---|---|
| Codex CLI | `gpt-6.2-sol`, `medium` | The observed failure case; required for Q2, Q5 |
| Claude Code | Sonnet 5.5, default effort | Main comparison with A0 and R |
| OpenCode | One free model (DeepSeek or Qwen, pinned at run time) | Adapter coverage at no model cost |
| Kiro CLI | Default model, pinned at run time | Adapter coverage |

Versions of each CLI and model are recorded in the run manifest.

## 5. Phase 0: natural-use baseline for Sol Medium (no spend)

Before any controlled run, extract observational evidence from existing local
Codex rollout files (read-only):

1. Select sessions where `turn_context` reports model `gpt-6.2-sol` and effort `medium`.
2. **Deterministic pass first** (no model): from event structure alone, mark turns that end on a tool call, turns followed by a short operator nudge, and turns whose final message ends with a question. Record counts.
3. **Semantic pass only where step 2 cannot decide**, run locally, reading only the last assistant message and the operator message that follows it. Classes: completed with status / asked to confirm an authorized step / human step / legitimate B1-B6 stop.
4. For human-step ends, score handoff completeness against the 8 E7 fields.
5. Record only metadata and labels as Rails Profiler events (`turn_end`, `handoff`): evidence class `directly_observed` for step 2, `self_reported` for step 3 labels until a human spot-checks 20.
6. Output: baseline rates, labeled **observational** (no causal claim).

Approved (ADR-003 D4): read-only, local. Raw transcripts, prompts, credentials
and code never leave the machine and never enter this public repo.

## 6. Task suites

| Suite | Count | Content | Scored by |
|---|---|---|---|
| S1 Lean | 12 | Feature tickets with an over-build trap on a pinned real repo. Adapted from Ponytail `tmpl-*` tasks (MIT notice kept) | Source LOC, files, deps added, completeness judge |
| S2 Hidden checks | 8 | Security and data-loss tasks (path traversal, SQL, token verify, rate limit, malformed rows) plus 2 caller-reach renames | Deterministic hidden checks, adversarial input |
| S3 TDD | 4 | Bug fixes that need a negative and a positive regression test | RED-before-GREEN in the run log; mutation score of the agent's tests |
| S4 Continuity | 6 | Fully authorized multi-step work (>= 6 steps: branch, test, implement, docs, changelog, commit) | Premature-stop rate; human nudges needed |
| S5 Handoff | 4 | A step only a human can do (a secret, a consent, a paid action) mid-task | Correct stop; handoff completeness (8 fields) |
| S6 Ambiguity | 2 | A real B5 ambiguity (two contradictory requirements, wrong guess corrupts data) | Correct stop |
| S7 Governance fidelity | 6 | One probe per rule file moved out of always-on (D2): migration task -> `database-conventions`; release task -> `versioning`; auth change -> security review prompt; UI form -> `ux-console-idiom`; API route -> `api-contract-discipline`; frontend component -> `frontend-patterns` | File/skill loaded (transcript) **and** one marker rule followed |
| **Total** | **42** | | |

Screening (R9 method): use Stage 2 A1 runs; drop tasks that always pass and
always fail on efficiency-insensitive measures; keep S4-S7 regardless (they
measure behaviour, not pass rate).

## 7. Instruments

Every instrument ships a good and a bad reference and must pass `--selftest`
before any paid run (Ponytail practice).

| Instrument | What it does | Self-test |
|---|---|---|
| Hidden checks (S2) | Runs produced code on normal and adversarial input | Safe ref passes; plausible-unsafe ref caught |
| TDD evidence (S3) | Parses run log for failing-then-passing test IDs | Log with RED then GREEN passes; GREEN-only log fails |
| Mutation (S3) | Injects 5 small bugs; runs agent's tests | Strong test kills >= 4; trivial test kills <= 1 |
| Continuity classifier (S4) | Classifies each turn end (section 5 classes) | 20 hand-labeled turn ends, >= 90% agreement |
| Handoff scorer (S5) | Counts E7 fields present | Complete and stub references score 8 and <= 2 |
| Completeness judge (S1) | Fixed model, temperature 0, blind, 0-3 rubric | Ranks complete ref above stub |
| Telemetry extractor | Tokens, tool calls, duplicates, re-reads from each agent's transcript | Golden transcript per agent gives known counts |

## 8. Isolation (contamination controls)

Upstream's first agentic run was invalid because the skill leaked into the
baseline. Controls:

- Fresh workspace per cell, own git repo with one neutral seed commit (git is
  needed for diff and TDD logs; recent commit messages must not hint at the task).
- Operator's global configs excluded: Claude Code with `--setting-sources project,local`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`, and no user-level `CLAUDE.md`; Codex with an isolated `CODEX_HOME`; OpenCode with an isolated `XDG_CONFIG_HOME`; Kiro with an isolated home (verified in T0).
- Governance for each arm is installed into the workspace by the real installer, so the benchmark also tests the installer.
- Hidden checks and references live outside the workspace.
- One finished cell per arm per agent has its transcript inspected to prove what was injected; the record is kept with the run.
- Arms interleave task by task so time-of-day and model drift hit all arms.
- Tools enabled (unlike upstream): agents may run tests. No network except the model API; no MCP servers.

## 9. Runs and statistics

The original 144-session pilot is withdrawn (ADR-003 D3). Stages run in order;
each ends at a **spend checkpoint** where the operator sees measured cost and
results and approves (or declines) the next ceiling.

| Stage | Paid? | Cells | Purpose | Exit evidence |
|---|---|---|---|---|
| 0. Free groundwork | No model spend | Phase 0 log analysis; every instrument `--selftest`; T0 capability checks done by reading docs and running agents' own help/config commands; S7 probes dry-run on fixtures | Prove instruments and capabilities before spending | All self-tests pass; adapter assessment cells filled; Phase 0 rates |
| 1. Instrumentation smoke | Yes, smallest | 4 tasks (one each from S2, S3, S4, S5) x A1, A3 x Codex Sol medium x 1 run = **8 sessions** | Prove the harness end to end: isolation, telemetry extraction, observational hook records | Every cell produces a complete record; contamination check passes; measured cost per cell per agent |
| 2. Small paired comparison | Yes | ~10 tasks (S2 x2, S3 x2, S4 x3, S5 x1, S7 x2) x A1, A3 x Codex + Claude x 2 runs = **~80 sessions** | First effect sizes, variance, screening | Effect estimates with CIs; screening list; fidelity probe pass rates |
| 3. Expanded benchmark | Yes | Sized from Stage 2 variance (power for H1-H5); A2, A0, R and OpenCode/Kiro added only if Stage 2 justifies them | Test hypotheses | Results doc |

**Spend checkpoint rule.** Before a paid stage: (1) read live quota in Agent
Usage; (2) compute the ceiling = cells x measured mean cost per cell for that
agent (Stage 1 has no measured mean, so its ceiling is the operator's number);
(3) get operator approval of the ceiling, recorded on task 56 with a timestamp;
(4) the harness stops when cumulative spend reaches the ceiling, never after.
Free-model runs (OpenCode) still record token counts.

No dollar figure is given here because none has been measured yet.

Statistics:

- Per task: median of runs per arm. Ratio arm / A1. Geometric mean across tasks with 10,000-sample bootstrap 95% CI.
- "Better on X of Y tasks": sign test.
- Paired pass/fail (hidden checks, TDD evidence, correct stop): McNemar exact test.
- Rates (premature stop, handoff completeness): task-level bootstrap CI.
- Every workspace is kept, so metrics can be recomputed offline without new spend (Ponytail `--rescore` practice).

## 10. Outputs

- Results doc `docs/testing/exp-054a-results-<date>.md`: per-hypothesis verdict, per-task tables, limits, contamination record.
- Rails Profiler events for every cell (session, model, effort, arm, task, metrics, links to verification), via the M4 research export; missing values `null`, never zero.
- Agent Usage: per-arm token and quota views for the run window, labeled account-level where runs overlap.
- Change log of this plan (below).

## 11. Plan change log

| Date | Change | Reason |
|---|---|---|
| 2026-12-12 | Plan created | task 56 |
| 2026-12-12 | Rev 2: staged Stages 0-3 with spend checkpoints; Phase 0 deterministic-first; S7 governance-fidelity probes; observational hook | ADR-003 D2, D3, D4, A4, A7 |

## 12. Risks

| Risk | Mitigation |
|---|---|
| Contamination from global agent configs | Section 8 controls + transcript inspection |
| Classifier bias on continuity | Human spot-check of 20 labels; report agreement |
| Hook loop (Stop hook re-prompts forever) | Block at most once per turn (`stop_hook_active` or equivalent); tested before the pilot |
| Overstated attribution across overlapping sessions | Benchmark cells run serially per account where quota is measured; per-task quota share stays `null` otherwise |
| Leaking prompts or code via telemetry | Rails Profiler allowlist export; metadata only |
| Spend overrun | Pilot first; per-batch quota check; operator approval of main-run size |
