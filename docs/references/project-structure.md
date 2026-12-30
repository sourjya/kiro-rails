# Project structure

[Back to the README](../../README.md)

The full tree with one line per file. For how steering files load and what triggers each hook, see [Catalog](catalog.md).

## Project Structure

```
.kiro/
├── steering/           # AI behavioral rules (always-on and on-demand)
│   ├── code-organization.md          # Runtime, folder structure, dev servers
│   ├── testing-standards.md          # Test folders, task-first discipline, TDD
│   ├── reusable-architecture.md      # Reuse, infra abstraction, centralized config
│   ├── error-handling-performance.md # Error handling, performance, observability, themed dialogs
│   ├── change-discipline.md          # Permissions, consistency, scope, deps, commits, changelog
│   ├── documentation-standards.md    # Docs taxonomy, spec quality, API versioning, roadmap
│   ├── git-and-focus-discipline.md   # Branch hygiene, commit cadence + checkpoints, request queue, DoD, bug workflow
│   ├── code-commenting-standards.md  # Docstrings, cross-references, section separators
│   ├── project-conventions.md        # Project-specific rules, code style, logging
│   ├── database-conventions.md       # DB architecture, credentials, migrations, ORM
│   ├── import-path-rules.md          # No deep relative imports - use aliases
│   ├── naming-conventions.md         # Test file naming mirrors source (auto-included)
│   ├── versioning.md                 # Semver, git tagging, release checklist (auto-included)
│   ├── frontend-patterns.md          # React hooks, event propagation, CSS layout, caching, component extraction, completion verification (fileMatch: tsx/jsx)
│   ├── api-contract-discipline.md    # Contract-first dev, response shapes, error contracts (fileMatch: api/routes)
│   ├── ux-pattern-registry.md        # Reference patterns for common screen types (manual)
│   ├── ux-console-idiom.md           # Console-idiom UX rubric - 9 families, severity scoring, ship gate (manual)
│   ├── review-policy.md              # When to trigger security and maintainability reviews
│   ├── chokepoint-logging.md         # Log recurring errors, categorize, promote to rules
│   ├── agent-boundaries.md           # The hard "never" rules - shortest always-on file, read first
│   ├── session-isolation.md          # Stay in your repo, no cross-repo git, no killing foreign processes
│   └── user-project-overrides.md     # YOUR customizations - never overwritten on upgrade
├── hooks/              # Automated quality gates
│   ├── comment-standards-check       # Verifies docstrings on staged files before commit
│   ├── changelog-maintenance         # Pre-commit: prints a draft changelog entry from git log
│   ├── lint-python-files             # Runs ruff check --fix on edited Python files
│   ├── security-tier1-precommit      # Pre-commit: blocks secrets, unsafe code, auth bypass
│   ├── security-tier2-feature        # Feature complete: full OWASP + business logic audit
│   ├── security-tier3-sprint         # Sprint end: full codebase + supply chain + headers
│   ├── fix-spiral-detector           # Prompt submit: warns if 3+ consecutive fix commits detected
│   ├── type-check-on-stop            # Agent stop: runs tsc/ruff after agent finishes responding
│   ├── commit-checkpoint-on-stop     # Agent stop: warns if work is left uncommitted on a branch
│   ├── variant-search-on-fix-branch  # Prompt submit: on a fresh fix/ branch, remind to search for variants
│   ├── package-manifest-verify       # File edit: verifies package.json/pyproject.toml includes
│   ├── changelog-consolidation-reminder # Prompt submit: warns if 10+ commits since last changelog
│   ├── bug-doc-completion-check      # File edit: verifies bug doc fields are complete
│   ├── adr-trigger-infra-changes     # File edit: suggests ADR when infrastructure changes
│   ├── focus-guard                   # Prompt submit: queue unrelated mid-task requests, don't thrash
│   ├── branch-hygiene-check          # Prompt submit: flag merged-undeleted and sprawling branches
│   ├── session-guard-check           # Prompt submit: detect cross-session interference on the working tree
│   ├── claude-export-freshness       # .kiro/ edited: remind to regenerate the committed .claude/ layer
│   ├── review-suggest                # Prompt submit: suggest relevant review prompts based on branch changes
│   ├── bug-scribe-on-fix            # File edit: scaffolds bug doc when # bug: marker detected in source
│   ├── bug-scribe-capture-diff      # Pre-commit: captures fix diff + solution into existing bug doc
│   ├── branch-delete-guard           # Shell command: blocks deleting a remote branch an open PR targets
│   ├── chokepoint-auto-promote       # File edit: drafts a steering rule when 3+ chokepoint entries share a category
│   ├── empty-catch-detector          # File edit: catches empty except:/catch{} blocks
│   ├── spec-validation-gate          # File edit: validates spec structure and required sections
│   ├── steering-frontmatter-lint     # File edit: validates steering inclusion modes
│   ├── deprecated-pattern-detect     # File edit: catches banned patterns (utcnow, window.alert, var)
│   ├── hardcoded-value-scan          # File edit: catches UUIDs, URLs, IPs and ports in source
│   ├── import-path-autofix           # File edit: catches ../../ deep relative imports
│   ├── test-file-scaffold            # File create: scaffolds the matching test file
│   ├── ux-preflight-gate             # Spec task start: UI tasks need a UX Intent Block
│   ├── bug-scribe-pattern-detect    # File edit: agent-powered pattern analysis on bug doc creation
│   └── test-quality-hint            # Test file saved: up to 3 Lacuna test-quality hints, never blocks (unreleased)
├── agents/
│   ├── code-security-reviewer.json   # Restricted-tool security auditor agent
│   ├── security-verifier.json        # Adversarial agent that disproves false positives
│   ├── ux-red-team.json              # Hostile UX reviewer that assumes the UI is flawed (read only)
│   └── ux-reviewer.json              # Restricted-tool UX auditor (browser MCP + read only)
├── skills/
│   ├── auth-implementation/          # Auth/SSO/OAuth flow checklist (auto-activates on auth keywords)
│   │   └── SKILL.md
│   ├── incident-response/            # Security incident containment, evidence, recovery (auto-activates on breach keywords)
│   │   └── SKILL.md
│   ├── spec-propose/                 # Create the spec folder: proposal, requirements, design, tasks
│   │   └── SKILL.md
│   ├── spec-implement/               # Implement an approved spec with TDD
│   │   └── SKILL.md
│   ├── spec-verify/                  # Verify the build against its acceptance criteria
│   │   └── SKILL.md
│   ├── spec-archive/                 # Move a verified spec to the docs archive, update the index
│   │   └── SKILL.md
│   └── review-guide/                 # Interactive review prompt guide (auto-matches "what reviews?", "which prompt?")
│       └── SKILL.md
├── prompts/
│   ├── review-code-security.md            # Tier-aware security audit (T1 pre-commit, T2 feature, T3 sprint)
│   ├── review-code-maintainability.md     # 33-point maintainability + refactor audit
│   ├── review-test-quality.md             # Test suite quality, coverage gaps, flakiness audit
│   ├── review-css-architecture.md         # CSS/styling consistency, tokens, specificity audit
│   ├── review-api-contracts.md            # API contract consistency, error schemas, versioning
│   ├── review-dependency-risk.md          # Dependency bloat, license, supply chain, vendor lock-in
│   ├── review-observability.md            # Logging, tracing, metrics, SLI/SLO, 3 AM test
│   ├── review-iac-consistency.md          # IaC security, naming, tags, Lambda sizing, drift
│   ├── review-cicd-pipeline.md            # Pipeline security, OIDC, gating, artifact integrity
│   ├── review-frontend-performance.md     # Core Web Vitals, React rendering, bundle, memory, CLS/INP
│   ├── review-ux-audit.md                # Persona cards, journey maps, heuristic sweep, anti-patterns
│   ├── review-ux-live.md                 # Live browser-walk UX review - 9-step protocol, rubric scoring, evidence discipline
│   ├── review-spec-readiness.md          # Pre-build spec hardening - 18 lenses, predicted issues, roadmap revision
│   ├── review-ai-agent-surface.md        # AI/agentic feature audit - OWASP ASI01-10, MCP Top 10, confidence gates
│   ├── review-commit-pr-discipline.md     # Commit and PR discipline check, drafts commit messages and PR text
│   ├── review-ux-preflight.md             # Pre-implementation UX gate: PROCEED / REVISE / BLOCK
│   └── review-hardcoded-values.md        # Hardcoded value scan - UUIDs, URLs, magic numbers, secrets, env assumptions
├── specs/              # Feature specifications (requirements → design → tasks)
├── templates/
│   └── tasks-template-tdd.md         # TDD task template with RED/GREEN/REFACTOR phases
└── settings/           # LSP and MCP configuration

docs/
├── backlog/            # INBOX.md - request queue for the focus/branch discipline protocol
├── decisions/          # ADR-###-name.md - Architecture Decision Records
├── architecture/       # Living technical documentation
├── roadmap/            # Planning, milestones, and sprint tracking
├── changelogs/         # CHANGELOG.md + dated rolling archives
├── bugs/               # BUG-###-name.md - bug reports with regression test requirements
├── ideas/              # Feature exploration (promoted ideas → _archive/)
├── technical-debt/     # Known debt items and remediation plans
├── testing/            # Test strategy and coverage reports
├── runbooks/           # Operational guides and setup instructions
├── references/         # External docs, research materials, API guides
├── engineering/        # Engineering process documentation + chokepoint log
├── guide/              # User guide for Kiro Rails itself (this repo only, not installed)
├── security/           # Security review reports and findings log
└── ux-reviews/         # UX review reports (UXR-###) with rubric-scored findings

scripts/
├── git-commit-push.sh  # Commit staged changes on a feature branch, optional --push (hooks always run, never touches main)
├── governance-inventory.sh # List every governance unit (steering section, hook, prompt, skill); --check verifies the classification TSV
├── branch-check.sh     # Detect branch collisions before they become duplicate-divergent files
├── branch-delete-guard.sh # Refuse to delete a remote branch that an open pull request targets
├── push-cadence-guard.sh # Pre-push check: docs-only pushes ride along with the next code push
├── git-hooks/pre-push  # Git hook template that runs push-cadence-guard.sh
├── session-guard.sh    # Detect concurrent-session interference on a shared working tree
├── export-to-tools.sh  # Generate flat config for Cursor / Copilot / Codex (delegates --claude)
├── export-to-claude.sh # Generate the full native .claude/ layer - single owner of .claude/
├── claude-guard-bash.sh # Claude PreToolUse guard: block cross-repo git (enforces session-isolation)
├── check-claude-fresh.sh # Verify the committed .claude/ is in sync with .kiro/ source
├── docs-catalog-check.sh # Verify README counts and that every shipped unit is listed in the docs
├── governance-probe.sh # Ask an agent CLI short questions and score replies against the rules
├── governance-hook-probe.sh # Find out which hooks really fire in an agent CLI session
├── migrate-kiro-hooks.sh # Convert legacy .kiro.hook files to .kiro/hooks/<id>.json
├── smoke-test-install.sh # Release sanity check for both installers
├── steering-drift-check.sh # Compare a project's steering with upstream Kiro Rails
├── steering-frontmatter-lint.sh # Validate steering frontmatter
├── verification-policy-check.sh # Check a verification policy file against the runner's schema rules
├── bug-scribe.sh       # Automated bug doc scaffolding from # bug: markers (zero tokens, deterministic)
├── test-file-scaffold.sh # Auto-create matching test file on new source file (zero tokens)
├── changelog-draft.sh  # Draft changelog entry from git log grouped by conventional-commit type
├── empty-catch-detect.sh # Detect empty except:/catch{} blocks (zero false positives)
├── deprecated-pattern-detect.sh # Catch banned patterns: utcnow(), window.alert(), var
├── import-path-autofix.sh # Detect ../../ deep relative imports, suggest @/ alias
├── hardcoded-value-scan.sh # Catch hardcoded UUIDs, URLs, IPs, ports in source
├── lib/template.sh     # Reusable template rendering library (KEY=value, KEY=@filepath)
├── lib/detect.sh       # Shared preamble for file-scanning detection scripts
├── lib/hook-input.sh   # Read one field from a hook's JSON event on stdin
├── lib/pr-graph.sh     # Shared GitHub pull-request lookups for branch governance scripts
└── style-survey.js     # In-page computed-style census for UX rubric evidence (D/K families)

logs/                   # Command output logs (gitignored)
```
