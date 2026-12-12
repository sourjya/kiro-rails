# Project Roadmap

## Current Version

v0.16.0

## Milestones

| Milestone | Target Date | Specs | ADRs | Status |
|-----------|-------------|-------|------|--------|
| M1: Project Setup | YYYY-MM-DD | - | [ADR-001](../decisions/ADR-001-tech-stack.md) | Not Started |
| M2: Core Feature | YYYY-MM-DD | `feat/feature-name` | - | Not Started |
| Governance v2: progressive loading, efficiency, delivery and verification (KRL-59, KRL-56, KRL-57) | v0.21.0 | [path forward](governance-path-forward-2026-12.md) | [ADR-003](../decisions/ADR-003-efficiency-governance-decisions.md) | In progress (P1) |

## Security Reviews

| SRR | Date | Scope | Findings | Report |
|-----|------|-------|----------|--------|
| SRR-001 | YYYY-MM-DD | Initial review | - | [Report](../security/SRR-001-YYYY-MM-DD.md) |

## Completed

| Version | Date | Shipped |
|---------|------|---------|
| v0.16.0 | 2026-07-08 | UX review tooling + interactive review guide - `ux-console-idiom.md` rubric (9 families, 44 checks, manual), `review-ux-live.md` browser-walk prompt, `ux-reviewer.json` agent, `style-survey.js` script, design tokens in overrides, `review-policy.md` UX triggers, `docs/ux-reviews/` taxonomy dir, `review-guide` skill, `review-suggest` hook, README "Getting Started with Reviews" section |
| v0.14.0 | 2026-06-28 | Security review enhancements - `incident-response` skill, supply chain integrity (SBOM/SLSA/namespace), cloud security baseline, GraphQL security, NIST CSF/ATT&CK/D3FEND compliance tagging, activation triggers on 5 prompts |
| v0.13.0 | 2026-06-11 | Git commit & PR discipline - merged `git-and-focus-discipline.md`, new `agent-boundaries.md`, defensive-checkpoint + meaningful-checkpoint + session-end commit rules, `commit-checkpoint-on-stop` + `variant-search-on-fix-branch` hooks, `review-commit-pr-discipline` prompt ([ADR-001](../decisions/ADR-001-git-commit-pr-discipline.md)) |
| v0.12.0 | 2026-06-05 | BONUS native Claude Code layer - `export-to-claude.sh` generator, `PreToolUse` cross-repo git guard, `.claude/` freshness enforcement |
| v0.11.0 | 2026-06-05 | Session isolation - `session-isolation.md`, `session-guard.sh`, `session-guard-check` hook |
| v0.10.0 | 2026-06-05 | Focus & branch discipline - `focus-and-branch-discipline.md`, `branch-check.sh`, `focus-guard` + `branch-hygiene-check` hooks, `docs/backlog/` queue |
