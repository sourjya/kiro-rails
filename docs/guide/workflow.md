# Daily workflow

[Back to the README](../../README.md)

How work moves from idea to merge: specs, TDD, git, bugs, session discipline and the documentation that falls out of it.

## Development Workflow

### Spec-Driven Development

Every feature follows the spec lifecycle:

1. Explore the idea in `docs/ideas/`
2. Create a spec in `.kiro/specs/<feature-name>/` with three files:
   - `requirements.md` - what the feature must do
   - `design.md` - how it will be built
   - `tasks.md` - ordered implementation steps (TDD phases)
3. Add the spec to `.kiro/specs/README.md` index and link it in `docs/roadmap/roadmap.md`
4. Create a `feat/<spec-name>` branch from `main`
5. Execute tasks in order, marking progress as you go
6. Merge to `main` when complete, then start the next spec

### TDD Cycle (Mandatory)

All implementation follows RED → GREEN → REFACTOR:

1. Write a failing test (RED)
2. Write minimal code to make it pass (GREEN)
3. Refactor while keeping tests green (REFACTOR)

No implementation code may be written before its test. The only exceptions are config files, migrations, docs, and build scripts.

### Git Workflow

```
main ──→ feat/A ──→ merge ──→ fix/B ──→ merge ──→ feat/C ──→ ...
```

- One branch per feature/fix - never mix unrelated work
- Never commit directly to `main`
- Stage the files for one change, then `bash scripts/git-commit-push.sh "feat: description"` to commit (add `--push` to push the branch); merge through a pull request
- Branch types: `feat/`, `fix/`, `ui/`, `test/`, `chore/`, `docs/`, `refactor/`
- Conventional commit messages required

### Bug Workflow

1. Assign the next `BUG-###` number
2. Create `docs/bugs/BUG-###-description.md`
3. Fix on a dedicated `fix/bug-###-description` branch
4. Add regression tests (both negative and positive) - non-negotiable
5. Update changelog and roadmap
6. Merge to `main`

> **With Bug Scribe (v0.19.0+):** Steps 1-2 are automated. Type `# bug: CATEGORY — description` in your source file and the hook scaffolds the bug doc instantly. The fix diff and commit message are captured into the doc automatically on commit.

Security reviews are part of this workflow too: see [Security Reviews](reviews.md#security-reviews).

## Focus, Branch & Session Discipline

Three of the most expensive failures in agentic development are invisible when they happen and only surface much later. kiro-rails encodes a guardrail for each - as always-on steering, backed by a hook and a real tool where the behavior is mechanically checkable.

**Task thrashing.** When you stack new requests mid-task, an agent tends to drop what it's doing and chase the latest one - leaving the original half-finished and bleeding unrelated changes (a CSS fix landing on an `auth` branch) into the wrong place. `git-and-focus-discipline.md` makes the default *file it, don't do it*: unrelated mid-task requests go to `docs/backlog/INBOX.md`, the agent acknowledges them and finishes the current task to a committed, merged checkpoint, then drains the queue. It diverts only when you explicitly say so. The `focus-guard` hook reminds the agent whenever there's uncommitted work on a branch.

**Branch sprawl.** Branches that are never merged-and-deleted pile up and silently diverge - two branches touching the same files on the same day produce duplicate-but-different versions, and "merge then delete" never happens. The discipline is one task per branch, merge-and-delete as a single motion, and a Definition of Done that isn't met until the branch is gone. `scripts/branch-check.sh` detects collisions *before* you fork a parallel branch, and the `branch-hygiene-check` hook flags branches merged but not deleted.

**Cross-session interference.** When multiple agent sessions share a machine, one launched for repo A can reach into sibling repo B and corrupt a different session's git state (`git -C /other/repo reset --hard`), or even kill its own terminal. `session-isolation.md` confines each session to its project root: no cross-repo git, no operating on trees or processes you don't own. `scripts/session-guard.sh` detects foreign actors on the working tree, and in Claude Code the [`PreToolUse` guard](other-tools.md#bonus-native-claude-code-support) *hard-blocks* cross-repo git before it runs.

## Spec Workflow Skills

Kiro-rails includes four workflow skills that provide a structured spec-before-code lifecycle - similar to [OpenSpec](https://github.com/Fission-AI/OpenSpec)'s propose/apply/archive pattern, but integrated with Kiro's native skill system and enforced by the spec validation hook.

| Skill | Purpose | Trigger |
|-------|---------|---------|
| `spec-propose` | Create a structured spec folder (proposal → requirements → design → tasks) | Starting new work |
| `spec-implement` | Implement against the spec using TDD, checking off tasks as you go | After proposal is approved |
| `spec-verify` | Verify implementation against acceptance criteria, generate coverage report | After implementation is complete |
| `spec-archive` | Move completed spec to `docs/architecture/specs/`, update index | After verification passes |

The `spec-validation-gate` hook fires automatically when any file in `.kiro/specs/` is edited, validating:
- Folder completeness (all 4 artifacts present)
- Proposal has required sections (Problem Statement, Proposed Solution, Scope)
- Requirements have testable acceptance criteria
- Tasks use checkbox format and are atomic

## Documentation That Writes Itself

Most teams say "we should document things" but have no enforcement. Kiro-rails makes documentation a side effect of the normal workflow - the agent does it automatically because the steering files and hooks require it.

**Changelogs are automated, not optional.** The `changelog-maintenance` hook runs before each commit and prints a draft entry from `git log` for the agent to refine into `CHANGELOG.md`. When the changelog exceeds 500 lines, the changelog rule has the agent archive it to a dated file. Entries are consolidated by feature, not one-line-per-commit noise.

**Architecture Decision Records (ADRs)** capture the *why* behind technical choices - what was decided, what alternatives were considered, and what the consequences are. Kiro-rails mandates ADRs before major implementations and wires them into the roadmap so decisions are traceable to the milestone where they were made. Ships with a ready-to-use [template](../decisions/ADR-000-template.md).

**Roadmap is a living document.** Specs link to milestones, ADRs link to roadmap rows, security reviews have their own tracking table. Plan changes require updating the roadmap and documenting the reason.

**Bug tracking has teeth.** Type `# bug: CATEGORY — description` in any source file and the [Bug Scribe](../../scripts/bug-scribe.sh) hook instantly scaffolds a full [bug document](../bugs/BUG-000-template.md) - metadata, code context, chokepoint log entry - zero tokens, deterministic. On commit, a second hook captures the fix diff and your commit message as the solution. Each bug doc is a self-contained importable ticket: problem, context, root cause, solution, diff, impact, regression tests, variant search, and lessons. Pattern tracking starts at bug #1, not at sprint retro.

**14 purpose-specific directories prevent the junk drawer.** Each `docs/` subdirectory has a defined purpose and placement rules. No files in `docs/` root. Ideas graduate from `docs/ideas/` to specs, then to archive.

---

Next: [Other tools](other-tools.md)
