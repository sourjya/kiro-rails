# Catalog: steering files and hooks

[Back to the README](../../README.md)

Every steering file and hook, with when it loads or fires. For prompts, agents, skills and scripts, see [Project structure](project-structure.md).

## Steering Files

Steering files in `.kiro/steering/` control how Kiro behaves in your project. Each file is a self-contained instruction set for one aspect of engineering discipline. The agent reads all `inclusion: always` files regardless, so splitting doesn't add context  - it just organizes it. Smaller focused files are easier for the agent to reason about than a monolith where TDD rules sit next to themed dialog rules.

They are included based on their `inclusion` setting:

| File | Inclusion | What It Covers |
|------|-----------|----------------|
| [code-organization.md](../../.kiro/steering/code-organization.md) | always | Runtime environment, folder organization (layer-first backend, feature-sliced frontend, graduation policy), dev server ports |
| [testing-standards.md](../../.kiro/steering/testing-standards.md) | always | Test folder organization, task-first discipline, TDD mandate (RED/GREEN/REFACTOR), testing requirements |
| [reusable-architecture.md](../../.kiro/steering/reusable-architecture.md) | always | Reusable component architecture, infrastructure abstraction (adapter pattern, factory instantiation, secure defaults, idempotency), centralized config & constants |
| [error-handling-performance.md](../../.kiro/steering/error-handling-performance.md) | always | Error handling standards, performance guidelines, themed dialogs (no native browser dialogs), observability-first design |
| [change-discipline.md](../../.kiro/steering/change-discipline.md) | always | Permission boundaries, consistency rules, change scope discipline, dependency minimalism, design principles, commit discipline, changelog rolling, repo hygiene, credentials |
| [documentation-standards.md](../../.kiro/steering/documentation-standards.md) | always | Documentation taxonomy (12 `docs/` subdirectories), spec quality standards, API versioning, roadmap planning, ADR-roadmap linking |
| [git-and-focus-discipline.md](../../.kiro/steering/git-and-focus-discipline.md) | always | Branch hygiene & collision detection, branch types/naming, commit discipline (defensive checkpoints, the "meaningful checkpoint" definition, never end a session with uncommitted work, Conventional Commits), standard lifecycle, request-queue protocol, Definition of Done, bug resolution + variant search, per-file conflict resolution |
| [code-commenting-standards.md](../../.kiro/steering/code-commenting-standards.md) | always | Module/class/method/property docstrings at all visibility levels, agent-readability requirement, cross-references, section separators |
| [project-conventions.md](../../.kiro/steering/project-conventions.md) | always | Project-specific rules, code style, command output logging |
| [database-conventions.md](../../.kiro/steering/database-conventions.md) | always | DB architecture, credentials, migrations, ORM conventions, transaction boundaries, connection pooling, engine-specific notes (PostgreSQL, MySQL, SQLite) |
| [import-path-rules.md](../../.kiro/steering/import-path-rules.md) | always | Ban on `../../` or deeper relative imports. `@/` alias for TypeScript, package imports for Python. One-level relative imports only for tightly coupled files |
| [naming-conventions.md](../../.kiro/steering/naming-conventions.md) | auto | Test file names mirror source file names (`auth_service.py` → `test_auth_service.py`, `auth.service.ts` → `auth.service.test.ts`) |
| [versioning.md](../../.kiro/steering/versioning.md) | auto | Semver, git tagging, release checklist, when to tag vs when not to tag, pre-1.0 beta rules |
| [frontend-patterns.md](../../.kiro/steering/frontend-patterns.md) | fileMatch | React hooks rules, event propagation, CSS flex/grid layout, cache invalidation, component extraction & reuse (prop parity), completion verification (build ≠ done), component completeness checklist (loaded for `*.tsx`/`*.jsx` files) |
| [api-contract-discipline.md](../../.kiro/steering/api-contract-discipline.md) | fileMatch | Contract-first development, response shape verification, error response contracts, rate limiting guidance (loaded for `api/`, `routes/`, `services/` files) |
| [ux-pattern-registry.md](../../.kiro/steering/ux-pattern-registry.md) | manual | Reference layout patterns for common screen types; load with `/ux-pattern-registry` when designing or reviewing UI |
| [ux-console-idiom.md](../../.kiro/steering/ux-console-idiom.md) | manual | Console-idiom UX rubric with 9 check families (44 checks), severity scoring, and ship gate; load with `/ux-console-idiom` when reviewing or generating console/admin UI |
| [review-policy.md](../../.kiro/steering/review-policy.md) | always | When to trigger security, maintainability, and UX reviews, output conventions, sequencing rules, report numbering |
| [chokepoint-logging.md](../../.kiro/steering/chokepoint-logging.md) | always | Log recurring errors on attempt #2+, categorize by pattern, promote to steering rules after 3 occurrences |
| [agent-boundaries.md](../../.kiro/steering/agent-boundaries.md) | always | The hard "never" rules (the non-negotiables) in their shortest form, with `→` pointers to the detailed files - the first thing an agent should read |
| [session-isolation.md](../../.kiro/steering/session-isolation.md) | always | Stay inside your project root, never operate on sibling repos (`git -C`/cross-repo PRs), verify before destructive git, never kill processes you didn't spawn |
| [user-project-overrides.md](../../.kiro/steering/user-project-overrides.md) | always | Your tech stack, ports, database engine, code style and domain constants. The only file you edit; never overwritten on upgrade |

### Progressive Loading

> **Unreleased** - lands in the next tagged release. See [docs/changelogs/CHANGELOG.md](../changelogs/CHANGELOG.md).

Not every rule needs to be in context on every prompt. A UX rubric matters when you review UI, not when you fix a database query. Each steering file's `inclusion:` front matter says when it loads, and `scripts/export-to-claude.sh` honors the same modes for Claude Code instead of pasting every file into one `CLAUDE.md`:

| Kiro `inclusion:` | Loads in Kiro | Claude Code export target |
|---|---|---|
| `always` (or none) | Every prompt | `.claude/CLAUDE.md` |
| `fileMatch` | When a matching file is in play | `.claude/rules/<name>.md` (`paths:` from `fileMatchPattern`) |
| `auto` | When the agent judges it relevant (needs `description:`) | `.claude/skills/<name>/SKILL.md` |
| `manual` | Only when you or a prompt point at it | `.claude/reference/<name>.md` |

On this repo, six files move out of the always-loaded context:

| | Words | ~Tokens |
|---|---|---|
| Before: loaded on every prompt | 18,618 | ~25K |
| After: always loaded | 13,981 | ~19K |
| Saved per prompt (loaded on demand) | 4,637 | ~6K |

That is a 25% cut in baseline context. The files moved: `ux-console-idiom` (~1,650 words), `frontend-patterns` (~1,235), `ux-pattern-registry` (~590), `versioning` (~580), `api-contract-discipline` (~440), `naming-conventions` (~115). Each loads only when its topic comes up.

The export rewrites references to moved files to their new `.claude/` path and appends an index of on-demand rules to `CLAUDE.md`, so the agent can still find them. An unknown mode falls back to `CLAUDE.md` with a warning; an `auto` file without a `description:` stops the export. Known limit: a path rule does not load when a matching file is changed by a shell command. To go back to the old single-file output, run `KR_CLAUDE_EXPORT=full ./scripts/export-to-claude.sh`.

### Customization Points

All steering files above are managed and overwritten on upgrade. Project-specific settings go in one file:

- `user-project-overrides.md` - tech stack, ports, database engine, code style, domain constants

## Automated Hooks

Hooks fire automatically on file edits or before tool use. They live in `.kiro/hooks/<id>.json`, the format Kiro CLI V3 and Kiro IDE 1.0+ load (`{"version": "v1", "hooks": [...]}`). Older `.kiro.hook` files are not loaded by Kiro CLI V3; convert your own with `bash scripts/migrate-kiro-hooks.sh`, and the installer offers to remove Kiro Rails' old copies on upgrade. Hook commands read the event (edited file path, shell command) from standard input via `scripts/lib/hook-input.sh`, so the same command works in Kiro and in the Claude export.

| Hook | Trigger | What It Does |
|------|---------|--------------|
| Comment Standards Check | Pre-commit | Scans staged `.py`/`.ts` files for missing docstrings and fixes violations |
| Changelog Check | Pre-commit | Prints a draft `CHANGELOG.md` entry from `git log`, grouped by type, for the agent to refine into a consolidated entry |
| Changelog Rolling | Steering rule, not a hook | The agent archives the changelog to a dated file when it exceeds 500 lines (`change-discipline.md`) |
| Lint Python Files | `.py` edited | Runs `ruff check --fix` via `uvx` and logs output |
| Security Tier 1 | Pre-commit | Blocks secrets, unsafe execution, auth bypass in staged files |
| Security Tier 2 | Feature complete (manual) | Full OWASP + business logic + BOLA/IDOR audit |
| Security Tier 3 | Sprint end (manual) | Full codebase + supply chain + headers + logging security |
| Fix Spiral Detector | Prompt submit | Warns if 3+ consecutive `fix:` commits detected - triggers root cause analysis |
| Type Check on Stop | Agent stop | Runs `tsc --noEmit` or `ruff check` after agent finishes responding |
| Commit Checkpoint on Stop | Agent stop | Warns if work is left uncommitted on a non-main branch at the session boundary - commit or stash before context is lost |
| Package Manifest Verify | `package.json`/`pyproject.toml` edited | Runs `npm pack --dry-run` to verify published artifact includes expected files |
| Changelog Consolidation | Prompt submit | Warns if 10+ commits since last changelog update - triggers consolidation |
| Bug Doc Completion | `docs/bugs/BUG-*.md` edited | Verifies root cause, fix, regression tests, and status are filled |
| ADR Trigger | Infrastructure files edited | Asks if the change warrants an Architecture Decision Record |
| UX Preflight Gate | Spec task start | If a task involves UI work, verifies a UX Intent Block exists for the phase; skips silently for backend-only tasks |
| Spec Validation Gate | `.kiro/specs/` edited | Validates spec folder completeness and that proposal/requirements/design/tasks follow the required format |
| Focus Guard | Prompt submit | If there's uncommitted work on a non-main branch, reminds the agent to queue unrelated requests instead of thrashing |
| Branch Hygiene Check | Prompt submit | Flags branches merged into main but not deleted, and warns when local branch count grows large |
| Variant Search on Fix Branch | Prompt submit | On a fresh `fix/` branch, reminds the agent to search every call site for the same defect class - the reported instance is rarely the only one |
| Session Guard Check | Prompt submit | Warns if another live session holds this working tree or if HEAD drifted unexpectedly (cross-session interference) |
| Claude Export Freshness | `.kiro/` source edited | Reminds to regenerate the committed `.claude/` layer so the Claude bonus does not drift from its Kiro source |
| Review Suggest | Prompt submit | Suggests relevant review prompts when your branch has enough work (5+ commits with UI, API, or auth changes) - one-line nudge, never blocking |
| Bug Scribe: Discover | `.py`/`.ts`/`.js`/`.go`/`.rs`/`.java` edited | Detects `# bug: CATEGORY — description` markers, scaffolds `BUG-###.md` doc with code context + chokepoint log entry. Zero tokens, deterministic. |
| Bug Scribe: Capture Diff | Pre-commit | When staged files contain a bug marker with an existing bug doc, injects the fix diff + commit message (solution) into the doc. Auto-stages the update. |
| Bug Scribe: Pattern Detect | `docs/bugs/BUG-*.md` edited | Agent-powered: counts bugs per category, flags trends at 2+, recommends guardrail promotion at 3+. Optional - disable for zero-token operation. |
| Test File Scaffold | `.py`/`.ts`/`.js` created | Auto-creates matching test file at correct path with imports and function skeletons. Idempotent - skips if test exists. |
| Import Path Autofix | `.py`/`.ts`/`.js` edited | Detects `../../` deep relative imports. Warns with correct alternative (`@/` for TS, package imports for Python). |
| Hardcoded Value Scan | `.py`/`.ts`/`.js`/`.go`/`.rs` edited | Catches UUIDs, URLs, IP addresses, port numbers in source files. Skips tests/config/constants. |
| Empty Catch Detector | `.py`/`.ts`/`.js` edited | Catches empty `except: pass` and `catch {}` blocks. Zero false positives - an empty catch is always wrong. |
| Deprecated Pattern Detect | `.py`/`.ts`/`.js` edited | Catches `datetime.utcnow()`, `window.alert()`, `var` keyword, excessive `console.log`. Configurable pattern list. |
| Chokepoint Auto-Promote | `chokepoint-log.md` edited | Agent-powered: counts entries per category, drafts steering rule promotion when 3+ share a pattern. |
| Branch Delete Guard | Shell command (remote branch delete) | Blocks deleting a remote branch while an open pull request targets it, so dependent pull requests are not closed unmerged |
| Steering Frontmatter Lint | `.kiro/steering/` edited | Validates that every steering file has an explicit, valid `inclusion` mode |
| Test Quality Hint *(unreleased)* | Test file saved (`tests/`, `test/`, `*.test.ts`, `*.test.tsx`, `*.spec.ts`) | Runs [Lacuna](#test-quality-hints-with-lacuna) on the saved file and prints up to 3 test-quality hints. Never blocks. Silent when the file is clean or Lacuna is not installed. |

**Hints are instructions, not noise.** Several hooks print a hint instead of blocking. `agent-boundaries.md` (the shortest always-on file) tells the agent what to do with one: *"When a gate or hook prints a hint, apply its fix. Never weaken, skip or delete a test to make the hint go away."* *(Unreleased.)*

## Test-Quality Hints with Lacuna

> **Unreleased** - lands in the next tagged release. See [docs/changelogs/CHANGELOG.md](../changelogs/CHANGELOG.md).

[Lacuna](https://github.com/sourjya/lacuna-mcp-server) audits a codebase for testing gaps: missing negative-path tests, weak assertions, brittle, slow or redundant tests. It ships as an MCP server (`lacuna-mcp-server`) for guided audits and as a model-free CLI (`lacuna scan`) for hooks and CI. The scan calls no model and writes its results to `.lacuna/findings.json`.

kiro-rails uses it in two places:

- **On save** - the `test-quality-hint` hook (`.kiro/hooks/test-quality-hint.json`) runs `lacuna scan --file <saved file> --format hints --max-hints 3` when you save a test file. The agent sees at most three hints and fixes them while the test is still open. The hook never blocks, and does nothing if `lacuna` is not on your `PATH`. The Claude Code export carries it too.
- **In review** - `/review-test-quality` (`.kiro/prompts/review-test-quality.md`) reads `.lacuna/findings.json` first when it exists. It cites each finding's fingerprint as evidence, verifies what Lacuna already found, and builds on it instead of re-deriving it.

**Install Lacuna** (needs [uv](https://docs.astral.sh/uv/getting-started/installation/)):

```bash
# CLI: puts `lacuna` (and `lacuna-mcp-server`) on your PATH for the hook
uv tool install git+https://github.com/sourjya/lacuna-mcp-server.git

# Optional: write .lacuna/findings.json for /review-test-quality
lacuna scan .
```

For guided audits in chat, also add the MCP server to `.kiro/settings/mcp.json` - see the [Lacuna README](https://github.com/sourjya/lacuna-mcp-server#quick-start) for the config. kiro-rails works the same without Lacuna; the hook just stays silent.

---

Next: [Project structure](project-structure.md)
