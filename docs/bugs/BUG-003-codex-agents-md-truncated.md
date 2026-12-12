# BUG-003: Codex read only the first 26% of the exported AGENTS.md

## Metadata

| Field | Value |
|-------|-------|
| **ID** | BUG-003 |
| **Ticket** | KRL-78 (found in KRL-61) |
| **Severity** | High |
| **Status** | FIXED (interim; full fix KRL-67) - pending merge |
| **Category** | Agent adapter / instruction delivery |
| **File** | `scripts/export-to-tools.sh` (`export_codex`) |
| **Reported** | 2026-12-12 |
| **Fixed** | 2026-12-12 |
| **Branch** | `fix/bug-003-codex-agents-truncation` |

## Problem

`export-to-tools.sh --codex` concatenated all 22 steering files, overrides first
then alphabetical, into `AGENTS.md`: 121,461 bytes. Codex CLI (0.171.0) loads at
most `project_doc_max_bytes` of project instructions, default 32,768, and
truncates the rest. From openai/codex `codex-rs/core/src/agents_md.rs`: an
oversized file is cut to the remaining budget with the warning "Loaded only
{remaining} of {size} bytes ... under the {}-byte project instruction budget".

So Codex read about 26%: overrides, agent boundaries, API contracts, change
discipline, chokepoint logging, commenting and part of code organization. Cut
off: testing standards (TDD), git and focus discipline (commits, branches,
request queue, Definition of Done), session isolation, review policy, versioning
and the rest. Sessions run on Codex models, including the Sol Medium sessions
behind EXP-054A, never saw those rules.

## Root Cause

The exporters were written per output format, not per agent capability. No
record of each agent's instruction limits existed, and no test compared
generated output to those limits. The Codex limit is in Codex's config and
source, not in the file-format docs the exporter was based on.

## Solution (interim)

`export_codex` now writes a size-aware projection:

1. **Rule index first** (about 2 KB): every steering file, when it applies
   (always / on demand with its file pattern or description / when relevant),
   and the instruction to open the full file before acting. Codex can read files,
   so rules past the limit stay reachable.
2. **Core files next:** overrides, `agent-boundaries`, `testing-standards`,
   `session-isolation`, `git-and-focus-discipline`, `change-discipline`.
3. Remaining `always`/`auto` files; `manual` and `fileMatch` files are
   index-only, matching Kiro, where they do not load automatically.
4. **Warning** naming every file that starts past the limit, and files that are
   only partly inside it.
5. `CODEX_PROJECT_DOC_MAX_BYTES` overrides the limit for projects that raised it.

Result: 98,189 bytes; inside the first 32,768: the index, overrides, agent
boundaries, testing standards, session isolation, all of git and focus
discipline, and the first lines of change discipline.

Full fix: the compact per-agent projection from the routing manifest (KRL-67),
and contract tests against a capability registry (KRL-79).

## Variant search

| Location | Finding | Action |
|---|---|---|
| `export_codex` | Reported instance | Fixed |
| `export_cursor` (`.cursorrules`), `export_copilot` | Same full concatenation; Cursor and Copilot limits not known | Not changed; limits to be recorded in the capability registry (KRL-79) |
| `.claude/CLAUDE.md` (2,661 lines) | No truncation, but the Claude docs advise under 200 lines and offer path-scoped `.claude/rules/` | Compact projection (KRL-67) |
| Generated `AGENTS.md` inside a Kiro workspace | Kiro always loads a root `AGENTS.md` in addition to steering (Kiro steering docs), so a committed export duplicates every rule | README now warns; installer behaviour reviewed in KRL-67 |

Found 1 confirmed instance (Codex) plus 3 related risks recorded for follow-up.

## Regression Tests

`tests/unit/test_export_to_tools.sh` runs the real exporter on a copy of this
repo's `.kiro/`:

| Test | Type | Status |
|------|------|--------|
| BUG-003: rule index names every steering file within the byte limit | Negative | Pass |
| BUG-003: core files start inside the byte limit | Negative | Pass |
| BUG-003: manual and fileMatch files are indexed, not inlined | Negative | Pass |
| BUG-003: exporter warns and names what Codex will cut off | Negative | Pass |
| BUG-003: a file only partly inside the limit is reported as partly cut | Negative | Pass |
| index has no empty description brackets (and the index exists) | Positive | Pass |
| project overrides stay the first rule body | Positive | Pass |
| no warning when the configured limit is large enough | Edge | Pass |

RED: 4/6 failed before the fix (`logs/test_export_to_tools-red.log`); the two
later assertions failed before their changes (14:40:10 run). GREEN: 8/8;
shellcheck clean; the other four suites still pass.
