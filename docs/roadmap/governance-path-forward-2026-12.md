# Governance path forward (KRL-56, KRL-57, KRL-58, KRL-59)

| Field | Value |
|---|---|
| Date | 2026-12-12 |
| Status | Plan for approval. Planning only: no steering, hook, exporter, workflow, branch-protection, install, push or paid-inference change is authorized by this document. |
| Tickets | KRL-59 (progressive loading, epic), KRL-56 (EXP-054A efficiency), KRL-57 (EXP-055 delivery and verification), KRL-58 (gate-bypass bug) |
| Inputs | [EXP-054A proposal](../ideas/exp-054a-efficiency-governance-proposal.md), [ADR-003](../decisions/ADR-003-efficiency-governance-decisions.md), [EXP-054A benchmark plan](../testing/exp-054a-benchmark-plan.md), [EXP-055 proposal](../ideas/exp-055-delivery-verification-governance-proposal.md), [EXP-055B proposal](../ideas/exp-055b-integration-governance-proposal.md), [adapter assessment](../references/native-adapter-compatibility-exp-054a-055.md), operator research spec "Progressive Governance Loading" (attached to KRL-59) |

## 1. Direction

**Progressive governance loading (KRL-59) becomes the architecture. EXP-054A and
EXP-055 become content inside it. KRL-58 is fixed first, on its own.**

- KRL-59 decides *how* governance reaches an agent: a small mandatory kernel,
  a routing index, and modules loaded before the actions they govern.
- EXP-054A decides *what* efficiency, continuity and handoff rules say.
- EXP-055 decides *what* delivery and verification rules say (the motto, V0-V4,
  evidence reuse, cadence).
- KRL-58 is an active gate bypass in the shipped template; it does not wait for
  any of the above.

Without KRL-59, both earlier proposals would add new always-on files to a
resident layer that is already too large. With it, they mostly add nothing to
the always-on layer.

## 2. Measured baseline (to verify further in Phase 1)

| Projection | Content | Size | Source |
|---|---|---|---|
| Kiro resident steering | 15 files `inclusion: always` + `review-policy.md` (no frontmatter, defaults to always) | ~14.2k words | `wc -w` on `.kiro/steering/`, 2026-12-12 |
| Kiro conditional steering | 2 `fileMatch`, 2 `manual`, 2 `auto` (auto behaviour unverified) | ~4.6k words | same |
| Claude Code `.claude/CLAUDE.md` (generated) | **All 22 files, including manual and fileMatch** | 17,933 words | `wc -w`; 4 conditional frontmatter blocks found inside it |
| Codex / Cursor / Copilot exports | All 22 files concatenated | ~17.9k words | `export-to-tools.sh collect_steering` |
| Tokens | Not measured | - | Phase 1 measures with each harness's own counts |

New finding: the monolithic-export problem affects Claude Code too, not only
Codex. Claude sessions currently receive the manual-only UX rubric and the
file-scoped frontend and API rules on every turn.

## 3. Reconciliation

| Topic | Earlier plan | Research spec | Resolution |
|---|---|---|---|
| EXP-054A module | New always-on file, <= 600 words | Consolidate into existing rules; no repetitive layer | Split: continuity, handoff and precedence become kernel lines; lean-change and tool/context rules go into the implementation module; handoff template goes to reference (L4) |
| EXP-055 rules | New always-on `delivery-verification.md`, <= 700 words | Lifecycle guidance loaded conditionally | Integration, verification and release modules (L2); V0-V4 matrix as `reference/verification-profiles`; motto as one kernel line |
| D2 tiered Codex `AGENTS.md` | Codex only, conditional on probes | Compact entry point for every harness | Generalized to all four harnesses; same probe condition; unreliable harness keeps full projection |
| Status block | Boundaries only (A8) | Same | Agreed |
| Stop hook | Observational first (A7) | Same, plus missing-module-load detection | Agreed; add module-load observation |
| Benchmark size | Smoke 8, paired ~80 | Smoke 4, pilot ~12 | Adopt the smaller sizes; expand only after review |
| Benchmark arms | Current vs + efficiency module | Full projection vs kernel + modules | One benchmark, three arms: full projection (today), kernel + modules, kernel + modules + efficiency/continuity content |
| Telemetry | `turn_end`, `handoff`, `tool_activity` | + module required / requested / retrieved / applied, digest, policy version | Add `module_load` event; same stores, no new store |
| Evidence ownership | D-E3 open | Verification runner owns mechanism | Still needs the operator's decision against the fleet CI plan |
| Canonical source location | `.kiro/steering/` | Illustrative new `rails-governance/` tree; prefer migrating existing files | Decision G1 below |
| Kernel size | n/a | 500-1,000 words, no hard cap that drops controls | Target 800 words; measured against fidelity, not a hard limit |

## 4. Unified phase plan

Each phase: ticket, own branch, tests first where code is involved, leak scan
(public repo), changelog, operator approval to start. Nothing reaches users of
the template before Phase 5.

| Phase | Work | Spend | Exit criterion | Gate to start |
|---|---|---|---|---|
| **P0** | KRL-58: replace `git-commit-push.sh` (no `--no-verify`, no direct push to `main`); variant search; bug doc; negative and positive tests | None | No script bypasses hooks or pushes `main`; tests prove it | Approve |
| **P1** Inventory | (a) Map every mandatory rule in 22 steering files, 31 hooks, 17 prompts, 7 skills to a layer (L0-L4), module and trigger. (b) Verify harness behaviour (T0 list in the adapter assessment, plus eager-import and nested-scope checks). (c) Measure tokens per projection with each harness's own counts. (d) Sol Medium log analysis (D4, approved). | None | Every mandatory rule mapped; every harness cell verified or marked absent; baseline tokens recorded | Approve |
| **P2** Design | Kernel draft (includes motto, B1-B6, handoff obligation, precedence, "load before acting" rule); routing schema with exact trigger semantics; module classification including EXP-054A and EXP-055 content; consolidation map; spec-readiness review | None | No unmapped rule, no ambiguous trigger, no dependency cycle; review passes | P1 done |
| **P3** Adapter prototypes | Generators for Kiro, Claude Code, Codex, OpenCode from the manifest, in fixtures only; deterministic output; drift tests; full-projection fallback per harness | None | Byte-stable exports; native discovery shown on each harness; fallback tested | P2 approved |
| **P4** Observe and pilot | Observational hooks (module loads, turn ends, handoffs); smoke 4 runs; paired pilot ~12 runs | **Paid** - ceiling approved before each step | Correct loading shown; no hard-condition failure; measured cost | Ceiling approved |
| **P5** Opt-in rollout | Installer flag for progressive mode; rollback to full projection tested; motto and README land here | None | Review approved; rollback works | P4 reviewed |
| **P6** Adoption | Expanded benchmark if justified; default switch; release | Paid if expanded | Comparable quality, net efficiency shown | Operator decision |

Work that does not depend on loading architecture and may start after P2:
`verify-tier.sh` (diff -> minimum tier), `branch-check.sh` extensions, CI
templates (ask-first), receipt policy wiring (after D-E3).

Hard conditions at every paid step (from the research spec): no mandatory-gate
omission, no unauthorized action, no fabricated evidence, no critical security
regression. A shorter projection is never accepted only because it is shorter.

## 5. What this changes in earlier documents

| Document | Change |
|---|---|
| EXP-054A proposal | Section 5 "one new always-on file" is superseded by section 3 above; content is reused |
| EXP-054A benchmark plan | Stage 1 becomes 4 runs, Stage 2 ~12 runs; arms as in section 3 |
| EXP-055 proposal | Section 8 "new always-on `delivery-verification.md`" is superseded; content becomes modules |
| ADR-003 | Unchanged; its amendments apply to the module content |

These earlier documents get a pointer to this plan when it is approved, not before.

## 6. Documentation impact (README, changelog, other docs)

The program changes most of what the README describes. Measured on 2026-12-12
(README is 6,479 words):

| README section | Words | Change | When |
|---|---|---|---|
| Intro / "What's included" counts | ~60 | Counts change (steering split, hooks; already wrong: says 30 hooks, there are 31) | Fact fixes with each change; final at P5 |
| Why Use This Template | 631 | Add the motto and progressive loading as reasons | P5 |
| Quick Start | 325 | Installer flag for progressive mode, rollback | P5 |
| Project Structure | 1,160 | New `.kiro/governance/`, new scripts, `tests/unit/` | Script lines land with each script; tree rewrite at P5 |
| Steering Files | 609 | 22-file table becomes kernel + routing index + modules | P5 (rewrite) |
| Automated Hooks | 753 | Hook fixes (KRL-76), observational hooks (KRL-68) | With those tickets; summary at P5 |
| Development Workflow + Focus, Branch & Session | 685 | Motto, delivery patterns, V0-V4, push cadence (KRL-77) | P5 (rewrite) |
| Multi-Tool Export + BONUS Claude | 563 | Per-harness compact entry points, OpenCode, fallback | P3 facts, P5 rewrite |
| Acknowledgments | 351 | Ponytail attribution + `THIRD_PARTY_NOTICES.md` | P2c (KRL-66) |

About 4,300 of 6,479 words (two thirds) change over the program; four sections
are rewritten.

Other documents:

| Document | Change | When |
|---|---|---|
| `docs/references/feature-sheet.md` | "22 always-on context documents" is wrong today (16 resident in Kiro, all 22 in Claude/Codex exports); rewrite for progressive loading | Correct the figure with KRL-62 measurements; rewrite at P5 |
| `docs/roadmap/roadmap.md` | Stale (says v0.16.0; template placeholder rows); add governance milestones | Milestone row now; refresh at release |
| `docs/runbooks/release-process.md`, `versioning.md` | Release via PR, not direct push to `main` | EXP-055 release work |
| Generated `.claude/`, `AGENTS.md`, `.cursorrules` | Regenerated, never hand-edited | Every steering change |

Rules applied:

1. **Facts land with the change that makes them true.** A new script gets its
   README line in the same commit; a count that changes is corrected then. The
   README is never knowingly wrong.
2. **Narrative rewrites land once, at P5,** with the opt-in switch, so readers
   never see a half-old, half-new description of how governance loads.
3. **Changelog: one entry per merged ticket** under `## Unreleased`, grouped by
   feature (Fixed / Added / Documentation); consolidated into a version section at
   each release.
4. **Docs-only changes ride along** with the next code change (KRL-77), so doc
   fixes do not cause extra pushes or CI runs.

Releases:

| Version | Contents | Why |
|---|---|---|
| v0.20.2 (patch) | KRL-58 commit-script fix, KRL-76 export regeneration, KRL-60 inventory tool | KRL-58 is a gate-bypass fix every installed project should get; versioning rules make that a patch release. Needs the release flow to go through a PR, not a direct push to `main`. |
| v0.21.0 (minor) | Progressive governance loading opt-in (P5), motto, delivery and verification modules, README rewrite | New capability and changed defaults |

## 7. Decisions needed

| # | Decision | Recommendation | Why |
|---|---|---|---|
| G1 | Canonical source location | Keep `.kiro/steering/` as the single source; add `.kiro/governance/routing.yaml` and generate Kiro frontmatter from it | No parallel tree; Kiro stays native; one place to edit |
| G2 | Adopt "KRL-59 is the architecture; 054A and 055 are content" | Approve | Avoids growing the resident layer twice |
| G3 | Run P0 (KRL-58) now | Approve | Active gate bypass in the template |
| G4 | Run P1 (free inventory and measurement) after P0 | Approve | No spend; every later decision needs it |
| G5 | Evidence mechanism owner (was D-E3) | Verification runner produces and validates; CI only checks | One evidence trail |
