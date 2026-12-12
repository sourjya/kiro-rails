# EXP-055B: Intelligent integration, dependency and CI governance (proposal)

Status: APPROVED for planning 2026-12-12. Extends EXP-055 (KRL-57). Research: KR-R01.

## 0. Triggering incident, as read live (2026-12-12)

| PR (verification-runner repo) | Base | State | Time (UTC) |
|---|---|---|---|
| #29 design | main | merged | 10:10:55 |
| #30 schema, stacked on #29 | the design PR's branch | **closed, not merged** | 10:10:57 |
| #31 policy loader (re-opened content of #30 on main) | main | merged | 10:17:04 |
| #32 size boundary fixtures | main | merged | 10:23:52 |
| #33 Phase B | main | merged | 10:34:41 |

#30 closed 2 seconds after its base branch was merged and deleted. The repo setting
`delete_branch_on_merge` is `false`, so the deletion came from the merge command, not the repo
setting (exact command not verified). The work survived only because it was re-opened as #31.
Kiro Rails had nothing that checked for a dependent PR before the parent branch was deleted.

## 1. Existing capabilities and gaps

| Area | Exists today | Gap |
|---|---|---|
| Delivery patterns | EXP-055 section 3: task branch, grouped feature branch, temporary integration branch, trunk with flags, optional release branch | No classification step that picks one; no stacking pattern at all |
| Divergence control | `scripts/branch-check.sh` (collisions); KRL-72 planned: age, behind-main, ownership, merged-but-alive | Does not know about PRs, bases, dependents |
| Verification tiers | EXP-055 section 4, V0 to V4; KRL-71 planned `verify-tier.sh` | Tiers are per change, not per stack or batch |
| Evidence reuse | EXP-055 section 5; the verification runner Phase 2 receipts; KRL-57 conformance check merged (PR #11); KRL-74 advisory wiring | Receipts not tied to a changing integration base |
| CI cost | EXP-055 section 6.2; KRL-73 templates (ask-first); KRL-77 docs-only ride-along | No stack-aware schedule; KRL-77 is absolute, needs a "blocked consumer" exception |
| Release separation | EXP-055 section 6.1 separates moments | No per-repo map of which merge starts a deploy or publish |
| Dependencies | the ticket tracker tickets have links; GitHub PRs have bases | Nothing joins them into one graph |
| Safety rules | Never force-push main; merge commit for multi-ticket PRs; never rebase-merge (KRL-57 reply) | Silent on rebasing feature branches inside a stack |

## 2. Work classification and integration decision matrix

Classify before branching. Inputs are deterministic: the ticket tracker links, `git` state, `gh` PR state.

| Class | Signal | Branch | Integration | Min tier at merge |
|---|---|---|---|---|
| Independent | no open dependency, no shared files with open branches | new task branch from main | own PR, merge when green | per diff (KRL-71) |
| Sequential, one deliverable | same ticket or spec, ordered tasks | reuse one feature branch | one PR at the end | per diff, highest task |
| Independently mergeable prerequisite | a contract, schema, fixture or lib that another ticket or repo needs | own branch from main | **merge first**, before dependents | V2 |
| Dependent, separate review | needs the prerequisite and its own reviewer | branch from main after prerequisite merges; else managed stack | own PR | V2 |
| Atomic | parts unsafe to merge alone (schema + migration + caller) | one branch | one PR | highest of parts |
| Docs and minor maintenance | docs-class paths only | ride along (KRL-77) | next code push or batch | V0 |
| Urgent security fix | security label or SRR finding | fix branch from main | own PR now, skips batching, never skips checks | V2, plus security review |
| Experimental | spike label | branch never merged as is | no PR to main; promote by new branch | none |

Rules:
1. **Prerequisite first beats stacking.** When the lower change is useful alone, merge it, then
   branch the dependent from the new main. This avoids a stack entirely.
2. **Blocked consumer overrides ride-along.** A docs, contract or fixture change that another
   ticket or repo is waiting on may be pushed and merged alone. The blocker must be named
   (ticket link). Verification and approvals are unchanged.
3. Stack only when the dependent needs separate review **and** the prerequisite cannot merge yet.

## 3. Branch and stack lifecycle state machine

States for a branch with a PR: `local` -> `pushed` -> `pr_open` -> `approved` -> `merged` ->
`retired`, plus `stacked_on(<parent>)`, `orphan_risk`, `closed_unmerged`.

| From | Event | To | Guard (must hold, else refuse) |
|---|---|---|---|
| any | delete branch B | retired | **no open PR has base = B** (else `orphan_risk`, refuse) |
| pr_open stacked_on P | P merged | pr_open on P's base | child retargeted; diff equals child-only commits; evidence re-checked |
| pr_open stacked_on P | P squash-merged | needs_rebase | child still holds P's original commits: must be rebuilt onto main before review continues |
| pr_open | base moved | stale_evidence | receipts bound to old base are invalid; re-verify at required tier |
| pr_open | force-push to a shared branch | refused | allowed only on the author's own unshared branch, never on main or a branch with dependents, never silently |
| pr_open | diff contains files of another open PR | contaminated | refuse merge until the extra files are removed or the parent merges |
| approved | new non-rebase commit | pr_open | approval is stale |
| merged | dependents exist | merged, keep branch | branch kept until every dependent is retargeted |

Recovery when an orphan already happened (as with #30): reopen if GitHub allows, else push the
branch again and open a new PR on the right base; link old and new PR on the ticket.

## 4. Native stacked PRs versus alternatives

GitHub stacked PRs are generally available since 2026-10-06
([changelog](https://blog.github.com/changelog/2026-10-06-stacked-pull-requests-generally-available/),
[reference](https://docs.github.com/en/pull-requests/reference/stacked-pull-requests)). Facts
from the reference: every PR in a stack is checked against the stack base's rules; merging a
layer needs all layers below it to pass; the stack must have a **fully linear history**; the
`gh stack` extension and the "Rebase stack" button keep it linear by **cascading rebase**;
landing can use merge commit, squash or rebase; workflows see `github.event.pull_request.stack`.

| Option | Fits our rules | Cost | Verdict |
|---|---|---|---|
| Prerequisite first, then branch from main | yes | one wait for the prerequisite | **default** |
| Grouped feature branch, one PR | yes, merge commit keeps commit history | one large review | default for one deliverable |
| Ordinary dependent branches (base = parent branch) | yes, with the section 3 guards | manual retarget; orphan risk (#30) | allowed with guards |
| Native stack | landing by merge commit is allowed; **but** cascading rebase rewrites the stacked branches, so commit SHAs change and receipts bound to them become invalid | CI runs on every layer unless gated by `stack.position` | **pilot only**, one repo, after ADR |

Open, not verified: whether `gh stack` works with the installed `gh` 2.45.0 (not installed, not
tried); whether server-side "Rebase stack" counts as a force-push for our hooks; whether
approvals stay valid in our rulesets (GitHub says they do when the diff is unchanged).

Proposed policy line: cascading rebase of an unmerged stack is allowed **only** through the
native tool, only on branches inside the stack, with evidence re-verified afterwards. It is not
a rebase-merge and never touches main.

## 5. Integration versus release

| Moment | Trigger | Starts CI | Starts release |
|---|---|---|---|
| Local commit | every checkpoint | no | no |
| Push | work unit done, local gate green | PR workflows only | no |
| Merge to main | review + required checks | push-to-main workflow | **only where the repo maps it** |
| UAT promotion | release candidate (V3) | deploy workflow | UAT only |
| Package publish | tag | publish workflow | package only |
| Production | V4 + human approval | deploy workflow | production |

New per-repo field `release_triggers` (in project overrides): which events start a deploy or
publish. A fixture or contract merge in a repo whose main auto-deploys must say so in the
integration receipt, and the agent must ask before merging if a deploy would follow.

## 6. CI scheduling (extends V0 to V4)

| Situation | Hosted runs | Rule |
|---|---|---|
| Checkpoint commits | 0 | local V0 only |
| Push of a finished unit | 1 per PR | `pull_request` only; no duplicate `push` run on feature branches |
| Push to main (merge) | 1 | `push` to main only |
| Superseded push on same PR | earlier run cancelled | `concurrency: { group: pr-<n>, cancel-in-progress: true }` |
| Stack of N | full suite only on the lowest unmerged layer and the top layer | other layers run a cheap job; uses `stack.position` |
| Expensive job not needed (docs-only) | job runs and passes quickly | the job **always reports** its required check name; it skips its steps inside the job, never by a workflow path filter, so required checks never stay pending |
| Valid receipt for exact head and base | job may skip its steps | only for V0 to V1 checks marked reusable; V2+ need CI origin (the verification runner contract) |

## 7. Integration decision receipt

A deterministic JSON record written by a new `scripts/integration-advice.sh` (read-only: git, gh,
the ticket tracker). Fields:

```json
{ "schema": "kiro-rails.integration-advice/1",
  "work_unit": "KRL-nn", "classification": "independently_mergeable_prerequisite",
  "branch": {"name": "...", "head": "<sha>", "base": "main", "behind_main": 0, "age_days": 1},
  "pr": {"number": 12, "state": "open", "base": "main", "approved": false, "checks": "pending"},
  "dependencies": {"blocks": ["RUN-nn"], "blocked_by": [], "open_dependents": []},
  "downstream_blockers": [{"ticket": "RUN-nn", "repo": "runner", "waiting_since": "..."}],
  "readiness": "needs_review", "tier": "V2",
  "evidence": [{"check": "unit", "receipt": "...", "valid": true, "origin": "local"}],
  "ci_minutes_estimate": {"value": 6, "source": "last 5 runs median"},
  "delay_cost": {"blocked_tickets": 1, "blocked_repos": 1},
  "recommendation": "push_and_open_pr",
  "approvals_required": ["human_merge"],
  "lifecycle": {"delete_after_merge": false, "reason": "open dependents"},
  "recovery": "if parent closes: reopen or re-push and open on main" }
```

Every field comes from a command output; unknown values are `null` with a reason, never guessed.
Delay cost counts blocked tickets and repos; it is not a money figure.

## 8. the verification runner interface requirements

| Need | From the verification runner | Kiro Rails does |
|---|---|---|
| Is evidence valid for head H on base B? | receipt query by head sha, base sha, check id | asks; never stores receipts |
| Base change invalidates evidence | receipts record base sha (`stack.base.sha` in CI) | treats a base change as stale |
| Origin | `local`, `ci`, `reviewer` (agreed, KRL-57) | maps tier to origin |
| Freshness | `max_age_hours` from policy | sets it per profile |

Ask the verification runner: does the receipt input identity include the **merge base** with the target, or
only the head tree? A stack rebase changes both.

## 9. Regression test strategy

Fake `git` repos and a fake `gh` (a script that serves recorded JSON), as in the probe tests.
One scenario file per case, each with a negative and a positive test:

| # | Scenario | Expected |
|---|---|---|
| 1 | delete parent branch with open child PR | refused, names child PR |
| 2 | parent merged, child retargeted | allowed; child diff = own commits |
| 3 | parent squash-merged | child flagged `needs_rebase` |
| 4 | child holds parent files | `contaminated`, merge refused |
| 5 | prerequisite blocks another repo | classified prerequisite; merge-first advice |
| 6 | docs-only prerequisite with blocked consumer | push allowed with named blocker |
| 7 | docs-only, no blocker | ride-along (KRL-77) |
| 8 | sequential tasks one branch | one PR, highest tier |
| 9 | two open branches touch same files | collision warning (branch-check) |
| 10 | superseded run | cancel config present in template |
| 11 | required check skipped by path filter | template lint fails |
| 12 | base moved after receipt | evidence `stale` |
| 13 | merge, force-push or deploy without approval | refused |

## 10. Tickets (filed or amended 2026-12-12)

| Ticket | Title | Priority | Depends on |
|---|---|---|---|
| **amend KRL-77** | add "blocked consumer" exception (named ticket) | high | - |
| **amend KRL-72** | add PR awareness: open dependents, orphan risk, contaminated diff | high | - |
| **KRL-82** | pre-deletion guard: refuse deleting a branch that is an open PR base (hook + script) | high | KRL-72 |
| **KRL-83** | `integration-advice.sh` receipt (section 7), read-only | medium | KRL-71, KRL-72 |
| **KRL-84** | work-classification rule in steering (section 2), one module, no duplication | medium | KRL-64/65 routing |
| **amend KRL-73** | stack-aware jobs, always-report required checks, per-repo `release_triggers` | medium | - |
| **amend KRL-74** | base sha in evidence validity | medium | the verification runner answer |
| **KRL-85** (ADR) | native stacked PR pilot decision (section 4) | low | ADR first |

## 11. Research metrics and pilot

Metrics, per repo per week, from git, gh and Actions data only:
hosted CI minutes per merged PR; runs per PR; superseded runs cancelled; time from prerequisite
ready to merged; time a downstream ticket is blocked; orphaned or closed-unmerged PRs; branches
alive after merge; merges that needed a later fix.

Pilot: two repos (Kiro Rails and the verification runner repo), four weeks. Week 0 baseline from history (no new
spend). Weeks 1 to 4 with the guard and advice script in advisory mode. Compare the same metrics.
Stop rule: any unauthorized merge, force-push or deploy, or any required check left pending,
stops the pilot. Native stacking is not part of this pilot.
