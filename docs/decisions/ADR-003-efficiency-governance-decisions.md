# ADR-003: Efficiency governance (EXP-054A) - decision record, revision 2

| Field | Value |
|-------|-------|
| **Status** | Proposed - decisions D1-D4 dispositioned; implementation not approved |
| **Date** | 2026-12-12 |
| **Decision Makers** | Operator (dispositions); agent (author) |
| **Ticket** | KRL-56 (linked: KRL-57 / EXP-055) |
| **Proposal** | [exp-054a-efficiency-governance-proposal.md](../ideas/exp-054a-efficiency-governance-proposal.md) |
| **Benchmark** | [exp-054a-benchmark-plan.md](../testing/exp-054a-benchmark-plan.md) |

## Context

Revision 1 of the EXP-054A proposal (commit `4f2a565`) compared Kiro Rails with
upstream Ponytail (MIT, `4b36f09`) and asked four questions (D1-D4). The operator
answered them with conditions and asked for amendments. This record holds those
answers and the amendments, so the proposal and plan can be checked against them.

## Decision Drivers

- Efficiency never overrides security, TDD, verification or architecture rules.
- Short replies never remove instructions a human needs to act.
- Authorized sequential work is finished unless a listed stop condition holds.
- Claims about agent capabilities (hooks, conditional loading) are verified, not assumed.
- Paid inference is staged and each stage has an approved ceiling.
- Rules are consolidated, not duplicated.

## Decisions (operator dispositions)

| # | Question | Disposition | Conditions |
|---|---|---|---|
| D1 | Module scope E1-E7 and the "do not import" list | **Approved in principle** | Subject to amendments A1-A7 below |
| D2 | Always-on-only Codex `AGENTS.md` | **Conditionally approved** | Phase-specific governance (migrations, release, security, UI) must stay discoverable, must load reliably when the task needs it, and must pass the governance-fidelity probes (benchmark Stage 0 / Stage 2) |
| D3 | 144-session pilot | **Not approved** | Replaced by staged pilot: instrumentation smoke -> small paired comparison -> expanded run, each after review of measured spend; expenditure ceiling approved before any paid inference |
| D4 | Sol Medium log analysis | **Approved, read-only, local** | Deterministic metadata extraction first; semantic classification only on the minimum interaction, locally; no export of raw transcripts, prompts, credentials or proprietary code |

Nothing in these dispositions authorizes pushing the public branch.

## Amendments to the proposal

| # | Amendment | Where applied |
|---|---|---|
| A1 | Precedence line is binding: security, TDD, verification and architecture rules win | Proposal section 5 |
| A2 | Concise reporting never removes actionable human instructions (E7 is exempt from brevity) | Proposal E5, E7 |
| A3 | Finish authorized sequential work unless B1-B6 holds | Proposal E6 |
| A4 | Conditional steering retrieval (`manual`, `fileMatch`, skills) is verified by fidelity probes, not assumed | Proposal section 6; benchmark Stage 0 and Stage 2 |
| A5 | Context budgets count repeated instruction loading (per turn, per subagent, after compaction) and cache behaviour (cached vs uncached input tokens) | Proposal E3, section 7 |
| A6 | Consolidate: amend existing rules and delete duplicate text rather than add parallel rules | Proposal section 5.3 consolidation map |
| A7 | Premature-stop hook starts **observational** (log only). Enforcement only after native availability, stop semantics, false-positive rate and permission boundaries are verified per agent | Proposal section 4; adapter assessment |
| A8 | Status block only at boundaries (task completion, handoff, blocker, end of an unattended run), not every turn | Proposal E5 |

## Considered Options

1. **Adopt Ponytail as-is** - rejected: weaker test rule, mode switches that lower gates, duplicate review and telemetry tools.
2. **Do nothing** - rejected: continuity and handoff failures remain undefined in governance.
3. **Amended module with staged evidence** - chosen.

## Consequences

### Positive

- Every efficiency rule is subordinate to existing gates by construction.
- No spend without a ceiling; no enforcement without measured false positives.

### Negative

- Slower path to enforcement; the hook spends at least one stage as log-only.
- D2 depends on probes that do not exist yet.

### Risks

- Observational hook data may be too sparse to judge false positives. Mitigation: combine with Phase 0 historical log analysis.
- Fidelity probes may show conditional loading is unreliable on some agents. Then that agent keeps the full export (D2 fails for it only).

## Links

- Delivery and verification governance: [exp-055 proposal](../ideas/exp-055-delivery-verification-governance-proposal.md) (KRL-57)
- Adapter assessment: [native adapter compatibility](../references/native-adapter-compatibility-exp-054a-055.md)
- Related research: R3, R6, R9 in [kiro-rails-improvement-recommendations-2026-07.md](../references/kiro-rails-improvement-recommendations-2026-07.md)
