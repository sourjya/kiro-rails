# EXP-055: Delivery and Verification Governance

> **Commit frequently. Integrate intelligently. Verify proportionately. Deploy deliberately.**

| Field | Value |
|---|---|
| Research program | KR-R01 |
| Experiment | EXP-055 (linked to EXP-054A) |
| Ticket | KRL-57 (linked: KRL-56; bug found during review: KRL-58) |
| Status | Proposal - planning only. No change to steering, hooks, exporters, branch protection or workflows until approved. |
| Date | 2026-12-12 |
| Companion docs | [ADR-003](../decisions/ADR-003-efficiency-governance-decisions.md), [EXP-054A proposal](exp-054a-efficiency-governance-proposal.md), [adapter assessment](../references/native-adapter-compatibility-exp-054a-055.md) |

---

## 1. Summary

The motto becomes Kiro Rails' delivery principle. Each clause owns one part of
the pipeline:

| Clause | Means | Owns |
|---|---|---|
| **Commit frequently** | Small, green, local commits at every checkpoint. Commits are cheap and private. | Commit cadence (exists today; kept) |
| **Integrate intelligently** | Choose when work reaches shared branches. Push and open PRs on purpose, not per commit or per ticket. | Branching patterns, push and PR cadence, divergence control |
| **Verify proportionately** | Depth of verification scales with risk and with how far the change travels. The floor never drops. | Verification tiers V0-V4, evidence reuse |
| **Deploy deliberately** | Only qualified artifacts move, by explicit promotion, with environment-appropriate authorization. | Release qualification, promotion, rollback |

What changes in today's setup, in short:

1. "One task = one branch = merge to main" becomes one of several declared
   **delivery patterns**. Commits stay frequent; integration stops being 1:1 with tickets.
2. "Every step on every change" becomes "**every tier's floor on every change**,
   higher tiers when risk or reach demands". No mandatory check is removed; checks
   move to the tier where they buy the most.
3. Verification results become **evidence with identity**, reusable only while
   their inputs are unchanged, and never a substitute for protected-branch CI or
   independent review.
4. Pushes, PRs, CI runs and deployments are **separate, deliberate moments**.
5. The script that every adopter is told to use today bypasses hooks and pushes
   `main` directly (KRL-58). It is replaced in Phase 1.

---

## 2. Current state and conflicts

| # | Today (file) | Conflict with the motto | Proposed change |
|---|---|---|---|
| K1 | `git-and-focus-discipline.md` Core Principle: every piece of work gets its own branch; merge to main when it works | Forces integration per task; no grouped features | Rewrite around the motto and declared delivery patterns |
| K2 | Part 6 Definition of Done steps 5-6: merged to main and branch deleted per task | Same | DoD splits: **task done** (V1 evidence, committed, on its stream) vs **integrated** (pattern-specific) |
| K3 | Part 4 lifecycle and `scripts/git-commit-push.sh` | Script runs `git add -A`, `commit --no-verify`, merges to `main` locally, `push origin main --no-verify` | Gate bypass and direct-to-main. Replace (KRL-58) |
| K4 | `agent-boundaries.md` Always #4 "merge-and-delete as one motion" | Correct for task branches, wrong for feature streams | "Retire a branch the moment its work is integrated" |
| K5 | Part 8 "Never start Phase 2 before Phase 1 is merged to main" | Blocks integration-branch pattern | Keep for task branches into main; feature streams use their own integration criteria |
| K6 | `review-policy.md` T1/T2/T3 security tiers | Already proportionate, but separate from test/CI tiers | Map T1->V1, T2->V3, T3->V4 (section 4.3) |
| K7 | `versioning.md` release checklist pushes `main --tags` | No artifact qualification or promotion step | Becomes V4 + promotion (section 6) |
| K8 | No push, PR or CI cadence rule in Kiro Rails | Push-per-change and repeat CI runs | Section 6 |

The operator's private global principles ("one-liner gets the same process",
the single pipeline line) also need a matching amendment. That file is outside
this repo; the change is proposed to the operator separately and is not written here.

---

## 3. Integrate intelligently: branching patterns

### 3.1 Patterns

A project declares one **default** pattern in `user-project-overrides.md`
(new `## Delivery Pattern` section) and may use others per initiative. No
permanent `develop` branch in any pattern.

| Pattern | Use when | Branches | Integrates into |
|---|---|---|---|
| P1 Task branches | Small independent changes | `feat/`, `fix/`, ... per task, short-lived (target < 2 days) | `main` via PR |
| P2 Feature stream | Several related tasks that only make sense together | One `feat/<feature>` branch; tasks land on it as commits or as task branches merged into it | `main` via one PR per coherent increment |
| P3 Integration branch | Substantial isolated initiative (multi-week, several contributors or agents) | Temporary `integration/<initiative>`; task branches merge into it | `main` at milestones; retired at the end |
| P4 Trunk-based | Mature CI, good test coverage | Very short task branches or direct-to-PR; unfinished work behind a feature flag or branch by abstraction | `main` continuously |
| P5 Release branch (optional) | A release needs stabilization while `main` moves on | Temporary `release/<version>`; fixes cherry-picked from `main` | Tag; retired after release |

Not required: one branch per ticket, one PR per ticket, one deployment per ticket.
A ticket may span commits on a stream; a PR may close several tickets.

### 3.2 Rules for every pattern

| Concern | Rule |
|---|---|
| Ownership | Every stream (P2, P3, P5) has a named owner (human or a named agent session) recorded in the ticket. Only the owner merges into it or rebases it. |
| Concurrent agents | Each agent session works in its own worktree on its own task branch (unchanged from `session-isolation.md`). Agents never share a working tree or commit directly to a shared stream branch. |
| Synchronization | Streams merge `main` in (not rebase, once shared) at least at each integration point and whenever `main` changes files the stream touches. |
| Divergence control | `branch-check.sh` extended to report, per stream: age, commits behind `main`, files overlapping other open branches. Defaults (overridable): warn at 3 days behind or 50 commits behind; block new task branches off a stream that is 7+ days behind until it syncs. |
| Integration criteria | Integration into `main` requires the V2 tier on the combined change (section 4), PR review, green hosted CI. Streams integrate in coherent increments: each one leaves `main` releasable (flags off if incomplete). |
| Retirement | A branch is retired (deleted locally and remotely) when its work is integrated. Integration and release branches are retired at milestone end. `branch-check.sh` lists merged-but-alive branches. |

---

## 4. Verify proportionately: verification tiers

### 4.1 Principle

- **Floor never drops.** Every behaviour change gets TDD evidence, affected
  tests, lint/type checks and a secret scan before it is committed as done.
- **Depth follows risk and reach.** The further a change travels (local ->
  shared branch -> release) and the riskier its paths, the higher the tier.
- **Escalation is mechanical.** A script reads the diff and assigns the minimum
  tier; humans and agents may raise it, never lower it. Unknown means escalate.
- **An agent cannot de-escalate.** Only the operator's explicit words can, and
  only for checks that are not mandatory floors.

### 4.2 Policy matrix

| Tier | Moment | Minimum mandatory checks | Evidence required | Runs where |
|---|---|---|---|---|
| **V0 Development feedback** | While editing | Tests for the code being changed (RED then GREEN), fast lint on touched files | None kept (inner loop) | Local, any |
| **V1 Task acceptance** | Before a task is called done / committed as complete | V0 + all tests in affected modules; type check; full lint; secret scan on staged files; TDD evidence (failing run before passing run); positive and negative cases; changelog entry if behaviour changed | Receipt: revision, test scope, results, RED/GREEN pair | Local |
| **V2 Shared integration** | Before work enters a shared branch (PR into `main`, merge into a stream) | V1 + full unit and integration suites for the repo; build; dependency audit if manifests changed; contract tests if shared interfaces changed; Tier 1 security review on the diff | Receipt on the merge-candidate revision; hosted CI result | Local then hosted CI (hosted is final) |
| **V3 Feature milestone qualification** | Feature or stream milestone; before a stream integrates a milestone into `main` | V2 + E2E for affected user flows; Tier 2 security review; maintainability review; migration ladder (test DB -> local dev DB, downgrade tested) if migrations; visual verification for UI | Review reports (SRR, MRR), E2E run, migration log | Local + hosted |
| **V4 Release qualification** | Before an artifact can be promoted beyond development environments | V3 on the release revision; full regression; Tier 3 security review (sprint/release); dependency snapshot; artifact built once, digest recorded; post-deploy smoke **with a write** in the target environment; rollback tested or scripted | Release record: revision, artifact digest, all reports, smoke result, approver | Hosted CI + target environment |

### 4.3 Escalation triggers (minimum tier at task acceptance)

| Change touches | Minimum | Extra checks added |
|---|---|---|
| Docs only (strict list; nothing a build reads) | V1 (lint) | Markdown lint; leak scan for public repos |
| Ordinary code | V1 | - |
| Auth, session, crypto, permission, input validation at a trust boundary | V2 | Tier 2 security review; negative tests for the abuse case |
| Dependency manifests or lockfiles | V2 | Dependency-risk review; licence check; lockfile committed |
| Infrastructure as code, deployment config | V2 | IaC review; plan/diff output attached |
| Database migrations | V3 | Migration ladder; downgrade tested; never edit applied migrations |
| Shared contracts (API schemas, events, exported types) | V2 | Contract tests on both sides; versioning check |
| CI/CD configuration, branch protection | V2 | CI pipeline review; operator approval (ask-first) |
| Agent governance (steering, hooks, skills, `CLAUDE.md`) | V2 | Frontmatter lint; exporter freshness; operator review |
| Unknown or unclassifiable path | V2 | - |

Security review mapping: T1 (pre-commit) is part of V1; T2 is part of V3 and of
any V2 escalation that lists it; T3 is part of V4.

### 4.4 Where the existing pipeline steps went

| Old step ("Branch -> Tests -> PR -> CI -> Merge -> Deploy -> Smoke -> Verify") | New home |
|---|---|
| Branch | Delivery pattern (section 3) |
| Tests | V0/V1 every change |
| PR, CI, Merge | V2 at integration (per increment, not per commit) |
| Deploy, Smoke, Verify | V4 + promotion (section 6) |

Every step still happens. It happens at the integration or release moment
instead of being repeated for each commit.

---

## 5. Verification evidence (receipts)

### 5.1 Policy

A **receipt** is a record that a named set of checks passed on a named state.
Reusing a receipt avoids re-running deterministic checks whose inputs have not changed.

Required fields:

| Field | Meaning |
|---|---|
| `revision` | Commit SHA and tree hash the checks ran on |
| `inputs` | Fingerprints of every input in scope: source files read by the tests, test files, fixtures |
| `scope` | Exact check list and test IDs run (not "the tests") |
| `dependencies` | Lockfile hash(es); resolved toolchain versions |
| `config` | Hash of config that changes behaviour (env templates, build and test config) |
| `environment` | OS, runtime versions, container image digest where used |
| `result` | Pass/fail per check, counts, duration |
| `provenance` | Producer (tool and version), executing identity (human, agent session), time, and whether run locally or in hosted CI |

### 5.2 Validity rules

1. A receipt is valid for reuse only if **every** fingerprint matches the current state.
2. Any change to a relevant input invalidates it. "Relevant" is computed by the
   mechanism, not judged by the agent. When the mechanism cannot compute
   relevance, the receipt is invalid.
3. Receipts expire after a project-configured time even if unchanged (default 7 days),
   because external dependencies and services drift.
4. Non-deterministic checks (E2E against live services, model reviews, flaky-marked
   tests) are never reused.
5. Reuse is recorded: the PR or release record names the receipts it relied on.

### 5.3 What evidence reuse can never replace

- Hosted CI on protected branches (receipts are produced on an agent's machine;
  a local file can be faked; hosted CI keeps the final say).
- Independent verification and review required by policy (security verifier,
  human approval, required reviewers).
- V4 checks on the actual release artifact.
- Any check the operator has marked "always rerun".

### 5.4 Ownership

| Concern | Owner |
|---|---|
| What a receipt must contain, when reuse is allowed, what it cannot replace | **Kiro Rails** (this policy) |
| Producing, storing, fingerprinting, invalidating receipts; running checks | **Verification runner** (mechanism; see section 7) |

---

## 6. Deploy deliberately: CI and deployment cadence

### 6.1 Separate moments

| Moment | Purpose | Trigger | Minimum tier | Notes |
|---|---|---|---|---|
| Local commit | Save a green checkpoint | Agent or human, often | V0/V1 | Commit hooks run; never `--no-verify` |
| Backup push | Off-machine safety copy | Optional | Secret scan | No CI, no PR |
| Ready | Mark an increment for integration | Owner | V1 receipts present | - |
| Integration batch / PR | Bring an increment to a shared branch | Deliberate, per coherent increment | V2 | One push per increment; PR keeps review and audit trail |
| Hosted CI | Independent verification | PR events | V2 | Final gate for shared branches |
| Merge | Land on `main` or stream | After review + green CI | V2 | Squash or merge per project choice |
| Artifact build | Create the deployable | On `main` / release tag | V4 inputs | Built once; digest recorded |
| UAT / staging deploy | Validate in a production-like environment | Deliberate promotion of a recorded artifact | V3 passed | Environment approval as configured |
| Production promotion | Release | Explicit authorization | V4 passed | Same artifact digest as UAT; smoke with a write; rollback ready |

### 6.2 CI cost and noise rules

1. **No push to test.** Run the tier locally first; push when the increment is ready.
2. **Push budget:** at most two hosted CI runs per PR without a logged reason for a third.
3. **Cancel superseded runs** (concurrency group per branch/PR).
4. **No duplicate triggers:** do not run both `push` and `pull_request` workflows for the same commit on feature branches.
5. **Path filters / change classes** so docs-only increments get the light lane.
6. **Comprehensive regression** runs at V3 and V4, and on a schedule, not on every push.
7. **Batch related small increments** (a daily integration batch is a valid project choice) while keeping each increment reviewable.

### 6.3 Deployment rules

- Only artifacts with a V4 release record may reach production.
- The artifact promoted to production is byte-identical (same digest) to the one verified in UAT.
- Each environment declares who may authorize promotion (CI environment protection rules).
- Migrations follow the ladder (test -> local dev -> staging -> production), never skipping a level.
- Every production promotion has a scripted rollback and a post-deploy smoke test that performs a write.

---

## 7. Integration contracts (minimum interfaces)

Kiro Rails defines **policy and the contract**. The products below implement
them. Kiro Rails does not implement their responsibilities. The mapping of each
role to a specific product in the reference deployment is kept on the ticket,
not in this public repo.

| Role | Kiro Rails needs from it (minimum) | Kiro Rails gives it |
|---|---|---|
| **Verification runner** (execution and evidence) | Run a named check scope; emit a receipt with the 5.1 fields; answer "is receipt R valid for the current state?"; report invalidation reason | Tier definitions, check lists per tier, reuse rules |
| **Usage monitor** (Agent Usage) | Tokens (cached/uncached), cost or quota delta, turns, by model and effort, per session; live quota before paid stages | Session tags: task, arm, tier |
| **Ticket tracker** | Link ticket <-> commit SHA <-> PR <-> receipt <-> release record; record approvals with timestamp; allow one PR to close several tickets | Commit trailer / PR body conventions |
| **Code intelligence** | Given a diff: callers and dependents touched, affected tests, shared contracts touched, risk paths (feeds the tier classifier and E2 scope map) | Risk path list per project |
| **Attribution store** (Rails Profiler) | Store `turn_end`, `handoff`, `tool_activity`, verification and release events with evidence classes; link session -> commit -> receipt -> release | Event shapes and evidence-class rules |

Contract rules:

- Each interface is read-only from Kiro Rails' side except where it records an event.
- Every value carries an evidence class; missing values are `null`, never zero.
- No interface may require Kiro Rails to store prompts, code or secrets.
- Where a role is not installed, Kiro Rails falls back to its local scripts
  and marks the evidence as unavailable rather than inventing it.

"Code intelligence" was not found as an existing component during this review;
its interface is defined here so an implementation can be chosen later.

Open ownership question (D-E3): a receipt mechanism is also planned inside the
operator's fleet CI tooling. Two receipt producers would split the evidence trail.
One owner must be chosen before Phase 2.

---

## 8. Motto rollout: how it changes the setup

| Where | Change | Type |
|---|---|---|
| `git-and-focus-discipline.md` | Core Principle rewritten as the motto with one line per clause; Parts 4, 6, 8 aligned with delivery patterns (K1, K2, K5); Part 4 points to new scripts (K3) | Steering (consolidate, not add) |
| `agent-boundaries.md` | Always #4 reworded (K4); Never #1 unchanged (no direct commits to `main`) | Steering (one line) |
| New `delivery-verification.md` (always-on, <= 700 words) | Tier matrix summary, escalation triggers, evidence rules, deploy rules; detail stays in this doc | Steering (new) |
| `review-policy.md` | Tier mapping T1/T2/T3 -> V1/V3/V4 (K6) | Steering (consolidate) |
| `versioning.md` | Release checklist becomes V4 + promotion (K7) | Steering |
| `user-project-overrides.md` | New sections: Delivery Pattern, Risk Paths, Divergence Limits, Receipt Expiry | Template |
| `README.md` | Motto under the title; new "Delivery Principles" section next to Development Workflow; Development Workflow rewritten to show patterns and tiers | Docs |
| `docs/references/feature-sheet.md` | Motto + tiers as a feature | Docs |
| `.claude/`, `AGENTS.md`, `.cursorrules`, Copilot file | Regenerated by exporters; never edited by hand | Generated |
| `scripts/git-commit-push.sh` | Replaced by `commit.sh` (hooks on, no merge), `integrate.sh` (push + PR at V2), no direct push to `main` (KRL-58) | Script |
| `scripts/branch-check.sh` | Adds age, behind-count, stream ownership, merged-but-alive | Script |
| New `scripts/verify-tier.sh` | Diff -> minimum tier + extra checks (section 4.3) | Script |
| Git hook templates | `pre-push`: push budget + receipt presence (advisory until a runner exists) | Hook template |
| CI templates | Concurrency cancel, path filters, no duplicate triggers, environment protection | CI (ask-first) |

Consolidation target: net always-on steering growth <= +500 words after the
rewrites of K1, K2, K5, K6.

---

## 9. Phased implementation plan (EXP-054A and EXP-055 together)

Each phase: tickets, its own branch, RED tests first, exporter freshness gate,
changelog, operator approval before starting. Phases are ordered so the most
dangerous current behaviour goes first.

| Phase | Content | Depends on | Gate to start | Exit evidence |
|---|---|---|---|---|
| 0 | This planning set (docs only) | - | - | Operator approves revised proposals |
| 1 | KRL-58 fix: replace `git-commit-push.sh`; variant search for other `--no-verify` and direct-to-main paths; bug doc; negative and positive tests | 0 | Approval | No script in the repo bypasses hooks or pushes `main`; tests prove it |
| 2 | Motto + consolidation: rewrite Core Principle, DoD, Parts 4/6/8, Always #4; add `delivery-verification.md`; README and feature sheet | 1 | Approval | Frontmatter lint, word budget test, exporters fresh |
| 3 | EXP-054A Stage 0 (free): Phase 0 Sol log analysis, instrument self-tests, T0 capability checks | 0 | D4 approved (done) | Adapter assessment cells verified; baseline rates |
| 4 | EXP-054A module text + consolidation map + observational stop hook | 3 | Approval | Hook never blocks (tests); records written |
| 5 | EXP-054A Stage 1 smoke (8 sessions) | 4 | Spend ceiling approved | Harness works; cost per cell measured |
| 6 | `verify-tier.sh` + overrides sections + `branch-check.sh` extensions | 2 | Approval | Classifier tests per trigger row; unknown -> V2 |
| 7 | Receipt policy wiring: `pre-push` advisory receipt check against the chosen runner | 6, D-E3 | Owner chosen; runner interface available | Receipt validity tests incl. invalidation and expiry |
| 8 | CI and deploy templates (concurrency, path filters, environments, V4 release record) | 6 | Ask-first approval (CI change) | Template tests; one pilot project adopts |
| 9 | EXP-054A Stage 2 paired comparison; then Stage 3 if justified | 5 | Spend ceilings approved per stage | Results doc |
| 10 | Release (minor version), after all gates and benchmark non-inferiority | 2, 4, 8, 9 | Release checklist (now V4) | Tag, changelog, exporters fresh |

---

## 10. Decisions needed

| # | Decision | Recommendation |
|---|---|---|
| D-E1 | Adopt the motto and the four-clause ownership (section 1) | Approve |
| D-E2 | Default delivery pattern for Kiro Rails itself | P2 feature streams for related work; P1 for isolated fixes |
| D-E3 | Single owner of the receipt mechanism (verification runner vs fleet CI tooling) | Verification runner owns producing and validating receipts; fleet CI only checks them |
| D-E4 | Start Phase 1 (KRL-58) ahead of the rest | Approve: it removes an active gate bypass from the template |
| D-E5 | Divergence and receipt-expiry defaults (3/7 days, 50 commits, 7-day expiry) | Approve as overridable defaults |
