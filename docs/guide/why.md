# Why Kiro Rails

[Back to the README](../../README.md)

The full case for the template: the problem, what changes when you add it, and everything it covers.

An opinionated project template for [Kiro](https://kiro.dev)-driven development. Steering files, automated hooks, documentation taxonomy, and workflow scripts that give your agentic IDE or CLI assistant persistent engineering discipline - TDD, spec-driven planning, security reviews, and structured documentation - from the first commit.

**What's included:** [22 steering files](../../.kiro/steering/) · [33 automated hooks](../../.kiro/hooks/) · [17 review prompts](../../.kiro/prompts/) · [4 agents](../../.kiro/agents/) · [7 skills](../../.kiro/skills/) · [1 TDD task template](../../.kiro/templates/) · 3 doc templates · 14 docs directories · [multi-tool export](../../scripts/export-to-tools.sh) · [native Claude Code layer](other-tools.md#bonus-native-claude-code-support)

## Why Use This Template

AI coding agents (Kiro, Claude Code, Cursor, Windsurf, Cline) are powerful but stateless - they don't remember your engineering standards between sessions. Without persistent guardrails, agents drift: skipping tests, inlining secrets, creating ad-hoc file structures, ignoring changelogs, or producing inconsistent code across features.

This template solves that by encoding your engineering standards as **[steering files](https://kiro.dev/docs/steering/)** - persistent context documents that your agent reads as it works: most load on every interaction, the rest when the task calls for them. The agent doesn't just write code; it follows your team's rules about how code should be written, tested, documented, and deployed.

**What changes when you add these steering files:**

| Category | Without steering | With steering |
|----------|-----------------|---------------|
| 📁 Structure | Ad-hoc folder structure | Layer-first backend, feature-sliced frontend, enforced |
| 📁 Structure | Magic numbers everywhere | Centralized constants - zero embedded literals |
| 🧪 Testing | Agent writes tests sometimes | TDD is mandatory - RED/GREEN/REFACTOR every time |
| 🔒 Security | Secrets slip into code | Pre-commit [hooks](https://kiro.dev/docs/hooks/) catch credentials automatically |
| 🔒 Security | AI features ship without audit | OWASP-aligned agentic surface review (ASI01-10, MCP Top 10) |
| 🎨 Frontend | `window.alert()` in UI code | Themed dialogs only - native browser dialogs forbidden |
| 🎨 Frontend | Extracted component passes empty props, looks broken | Prop parity audit mandatory - compare every prop against the original |
| 🔌 API | Frontend crashes on wrong response shape | Contract-first development - define schema before implementing |
| ⚡ Async | Race conditions from fire-and-forget | Async discipline - `mutateAsync` + await for dependent ops |
| 💾 State | State lost on page reload | Explicit persistence strategy required for all state |
| 📦 Packaging | Files missing from npm publish | Package manifest verification hook catches it automatically |
| 📋 Specs | Vague specs | [Spec](https://kiro.dev/docs/specs/) quality standards enforced before any code is written |
| 📄 Docs | No decision records | ADRs (Architecture Decision Records) linked to roadmap milestones |
| 📝 Docs | No changelogs | Agent updates changelog on every meaningful change |
| 🔧 Discipline | Agent refactors unrelated code | Change scope discipline - only touch what was asked |
| 🔄 Discipline | Fix-on-fix spirals (7+ commits) | Fix depth rule - stop after 2 failed fixes, map all paths |
| 🎯 Discipline | Stacked requests derail the current task | Request queue protocol - file it, finish current job, then drain the backlog |
| 🌿 Discipline | Branches pile up and silently diverge | Branch hygiene - merge-and-delete, collision detector before forking a branch |
| 🚧 Isolation | A parallel agent session corrupts another repo's git | Session isolation - stay in your project root, never `git -C` a sibling repo, working-tree lock detects foreign actors |
| 🐛 Bugs | Bug fixes ship with no record | [Bug Scribe](../../scripts/bug-scribe.sh) - type `# bug:` in code, get a full postmortem + diff + pattern tracking automatically |
| 🐛 Bugs | Same bug class keeps recurring | Pattern detection flags trends at 2+ and promotes to steering rules at 3+ |
| 🧪 Testing | New source file, no test file | [Test file scaffold](../../scripts/test-file-scaffold.sh) auto-creates matching test with imports and skeletons |
| 🔌 API | `../../` imports break on refactor | [Import path hook](../../scripts/import-path-autofix.sh) catches deep relative imports on save |
| 🔒 Security | Empty `catch {}` hides real errors | [Empty catch detector](../../scripts/empty-catch-detect.sh) - zero false positives, fires on save |
| 📁 Structure | Hardcoded URLs and UUIDs scattered in source | [Hardcoded value scan](../../scripts/hardcoded-value-scan.sh) catches magic numbers on save |

The steering files are plain Markdown. Kiro loads them natively, Claude Code gets a generated native layer, and Cursor, Copilot, Codex and Cline get exported config files (see [Other tools](other-tools.md)). They're designed for [Kiro](https://kiro.dev) but the principles apply to any AI-assisted development workflow.

What you get:

- **Code quality** - TDD mandate, spec-driven workflow, automated hooks on every edit and commit, 14-directory documentation taxonomy, git workflow rules preventing direct commits to `main`
- **Security** - three-tier OWASP-aligned audit (pre-commit → feature → sprint), AI/agentic surface review (ASI01-10, MCP Top 10), adversarial verifier agent, incident response skill, mandatory regression tests for bugs
- **Architecture** - reusable component design, infrastructure abstraction (adapter pattern), centralized config/constants, contract-first APIs, async discipline, state persistence rules
- **Observability** - error handling standards, performance guidelines (caching, pagination, N+1 prevention), observability-first design for pipelines, structured logging
- **Discipline** - permission boundaries (Always / Ask First / Never), change scope enforcement, fix spiral detection, focus & branch discipline (queue mid-task requests, merge-and-delete branches, collision detection), session isolation (no cross-repo git, working-tree lock), consistency rules, dependency minimalism, code commenting standards
- **Tooling** - auth implementation skill (SSO/OAuth checklist), package manifest verification, versioning/release process, maintainability review (33-point audit), chokepoint logging, Bug Scribe (automated bug docs from inline markers)

---

Next: [Install and customize](install.md)
