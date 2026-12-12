# Governance rule inventory (KRL-60, P1a)

| Field | Value |
|---|---|
| Ticket | KRL-60 (child of KRL-59, progressive governance loading) |
| Date | 2026-12-12 |
| Data | [governance-rule-inventory.tsv](governance-rule-inventory.tsv) - one row per unit: `id, layer, module, trigger, mandatory, notes` |
| Tool | `scripts/governance-inventory.sh` lists units; `--check` proves the TSV covers all of them (tests: `tests/unit/test_governance_inventory.sh`) |
| Status | Proposed classification. Final module boundaries are set in P2c (KRL-66). |

Re-check coverage at any time:

```bash
bash scripts/governance-inventory.sh --check docs/references/governance-rule-inventory.tsv
```

Result on 2026-12-12: `units=231 problems=0`.

## 1. What a unit is

| Kind | Unit | Count |
|---|---|---|
| steering | Each `##` section of `.kiro/steering/*.md`, plus each `#` section with its own body (for example `# Part 1 - Branch Hygiene`) | 176 |
| hook | Each `.kiro/hooks/*.kiro.hook` | 31 |
| prompt | Each `.kiro/prompts/review-*.md` | 17 |
| skill | Each `.kiro/skills/*/SKILL.md` | 7 |
| **Total** | | **231** |

`mandatory` values: `yes` (a rule an agent must follow when the trigger applies), `no` (guidance, intro or reference text), `config` (project settings), `enforcement` (a hook), `on-demand` (a review prompt or skill run when needed).

## 2. Layers (KRL-59)

| Layer | Meaning | Steering units | Steering words |
|---|---|---|---|
| L0 | Kernel: always loaded, non-negotiable | 18 | 1,708 |
| L1 | Routing index and project configuration | 12 | 467 |
| L2 | Lifecycle modules (planning, implementation, verification, integration, review, release, documentation) | 99 | 8,169 |
| L3 | Situational modules (database, API contracts, frontend UI, dependencies, bug fix, concurrent agents, pipelines) | 44 | 3,454 |
| L4 | Reference: rubrics, pattern registries, tables, examples, review prompts, skills | 58 | 3,065 |

Today every steering word except the 4 manual/fileMatch files is resident in Kiro
(about 14.2k words), and every word is resident in the generated Claude and Codex
files (about 17.9k words).

Indicative effect (word counts, not tokens; tokens are measured in KRL-62):

| Situation | Loaded under progressive loading |
|---|---|
| Any session (L0 + L1) | ~2.2k words before kernel compression; target ~1.2k after KRL-64 |
| Plus implementation work | + up to 4.6k (largest module; compression candidates noted in the TSV) |
| Plus a UI task | + 1.5k frontend-ui, rubric only on demand |
| Release task | + 0.6k release, + review tier as needed |

The largest saving comes from L3 and L4 material that is resident today but
irrelevant to most tasks (UX rubric 1.7k, UX patterns 0.6k, frontend 1.5k,
database 0.4k, API 0.4k), and from phase modules that apply only at one moment
(release, review, planning).

## 3. Findings

### 3.1 Duplicates (consolidate in P2c, KRL-66)

| Rule | Appears in |
|---|---|
| Never commit secrets | `agent-boundaries` Never #7, `change-discipline#security-credentials` |
| Never change out-of-scope code | `agent-boundaries` Never #8, `change-discipline#change-scope-discipline` |
| Dependency rules | `agent-boundaries` Never #6, `change-discipline#dependency-minimalism` |
| No blanket conflict resolution | `agent-boundaries` Never #3, `git-and-focus` per-file conflict section, Part 9 table |
| Never end a session uncommitted | `agent-boundaries` Never #2, `git-and-focus` section |
| Permission boundaries | `agent-boundaries` Never list, `change-discipline#permission-boundaries` |
| Commit discipline | `change-discipline#commit-discipline` (pointer), `git-and-focus` Part 3 |
| Request queue | `agent-boundaries` mid-task section, `git-and-focus` Part 5 |

### 3.2 Misplaced rules (resident everywhere, needed in one situation)

| Rule | Today | Should be |
|---|---|---|
| Themed dialogs | `error-handling-performance` (always) | L3 frontend-ui |
| API versioning | `documentation-standards` (always) | L3 api-contracts |
| Observability-first design | `error-handling-performance` (always) | L3 pipelines |
| Review tiers T1-T3 | `review-policy` (no frontmatter, so always) | L2 review / release, mapped to EXP-055 V1-V4 |

### 3.3 Conflicts with approved direction

| Rule | Conflict | Resolved by |
|---|---|---|
| `git-and-focus#core-principle` (one task, one branch, merge to main) | EXP-055 delivery patterns | Motto in kernel (KRL-64), integration module rewrite |
| `git-and-focus` Part 6 Definition of Done step 5 (merge per task) | EXP-055 K2 | Split task-done vs integrated |
| `git-and-focus` Part 8 ("never start Phase 2 before Phase 1 is merged") | EXP-055 integration branches | Scope to task branches |
| `agent-boundaries` Always #4 (merge-and-delete as one motion) | Feature streams | "Retire when integrated" |
| `agent-boundaries` Always #6 ("genuine ambiguity") | ADR-003 A3 stop list B1-B6 | Kernel stop list |
| `versioning#release-checklist` step 8 (pushes `main`) | No direct push to `main` | EXP-055 release flow |

### 3.4 Gaps: required modules with no rule text today

| Module | What exists | Missing |
|---|---|---|
| continuity and handoff | nothing in Kiro Rails | EXP-054A E5-E7 (stop list, boundary status, handoff schema) |
| delivery and verification tiers | review tiers only | EXP-055 V0-V4, delivery patterns, evidence policy |
| public-repositories | nothing | disclosure / internal-name rules before publishing |
| infrastructure | `review-iac-consistency` prompt only | rules for IaC changes |
| authentication | `auth-implementation` skill only | trigger rule to load it |
| ci-cd | `review-cicd-pipeline` prompt only | rules for CI changes, push cadence (KRL-77) |
| ai-features | `review-ai-agent-surface` prompt only | trigger rule |

### 3.5 Hooks needing verification (KRL-61)

- `bug-scribe-capture-diff`, `bug-scribe-on-fix`, `bug-scribe-pattern-detect` use a `trigger`/`action` file shape and event names (`fileEdit`, `beforeCommit`) that differ from the other 28 hooks (`when`/`then`, `fileEdited`, `preToolUse`). The Claude exporter already reports them as untranslatable. Whether Kiro runs them is unverified.
- Exported Claude hooks now act, not remind (KRL-18): `changelog-maintenance` wrote malformed drafts on every commit (fixed: BUG-002 / KRL-76), `variant-search-on-fix-branch` output is noisy, `fix-spiral-detector` appended to the chokepoint log on every prompt (fixed: one entry per branch), `branch-hygiene-check` deletes merged local branches.

## 4. Next steps

| Ticket | Uses this inventory for |
|---|---|
| KRL-62 (P1c) | Token measurement per layer and per projection |
| KRL-64 (P2a) | Kernel draft from the 18 L0 units (compress 1.7k to ~0.8k words) |
| KRL-65 (P2b) | Trigger vocabulary in the `trigger` column becomes the routing schema |
| KRL-66 (P2c) | Final module boundaries, duplicates removed, gaps filled |
