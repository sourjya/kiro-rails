# BUG-002: Hooks wrote to tracked files on every run (changelog drafts, duplicate chokepoints)

## Metadata

| Field | Value |
|-------|-------|
| **ID** | BUG-002 |
| **Ticket** | KRL-76 |
| **Severity** | Medium |
| **Status** | FIXED (pending merge) |
| **Category** | Hook side effects / repository hygiene |
| **Files** | `.kiro/hooks/changelog-maintenance.kiro.hook`, `scripts/changelog-draft.sh`, `.kiro/hooks/fix-spiral-detector.kiro.hook`, generated `.claude/settings.json` |
| **Reported** | 2026-12-12 |
| **Fixed** | 2026-12-12 |
| **Branch** | `fix/bug-002-changelog-hook-writes` |

## Problem

Once KRL-76 regenerated the stale `.claude/` export, the KRL-18 "remind → act"
hooks started running in Claude Code sessions:

1. `changelog-maintenance` ran `scripts/changelog-draft.sh` in **write** mode
   before every commit (Claude: `PreToolUse` on any Bash command whose text
   contains `git commit` or `git-commit-push.sh`, including a `gh pr create`
   whose title mentioned the script). Each run inserted a
   `## <date> — Draft (N commits since last update)` block under
   `## Unreleased`. The block duplicated curated entries, listed merge commits
   ("Merge pull request #2 ..."), added a level-2 heading that reads as a new
   version section, and, because it ran before the command, was swept into
   commit `3f37190`.
2. Variant: `fix-spiral-detector` runs on every user prompt. While 3 of the last
   5 commits were `fix` commits it appended a new numbered
   `### CP-NNN: Fix spiral detected ...` entry to
   `docs/engineering/chokepoint-log.md` on every prompt.

Observed 4 times during KRL-58/KRL-60 work (changelog); reproduced for the
chokepoint hook in a test repo.

## Root Cause

The hooks perform a write on a recurring event (every commit, every prompt) with
no idempotency: nothing checks whether the draft or entry already exists, and the
changelog hook writes even though its own description says it drafts for the
agent to refine. In Kiro the commit-time write was easy to miss; the Claude export
fires on more commands and made it constant.

## Solution

- `changelog-maintenance` now runs `scripts/changelog-draft.sh --dry-run`: the
  draft is printed for the agent, which writes the curated entry itself. Hook
  version 3.0.0 → 3.1.0.
- `scripts/changelog-draft.sh`: `git log --no-merges` (merge commits are not
  changelog material); the draft marker is an HTML comment instead of a `##`
  heading, so explicit write mode keeps the changelog structure valid; removed an
  unused variable.
- `fix-spiral-detector`: one auto-logged entry per branch; later prompts print
  "Already logged for <branch>" and still show the warning.
- `.claude/` regenerated; `check-claude-fresh.sh` OK.
- The draft accidentally committed in `3f37190` was removed in the following commit.

## Variant search

Checked every hook command in `.kiro/hooks/` for writes (`>>`, `sed -i`, `mv`,
`tee -a`), branch deletion, and scripts that write files.

| Hook | Behaviour | Verdict |
|---|---|---|
| `changelog-maintenance` | Wrote draft every commit | **Fixed** |
| `fix-spiral-detector` | Appended entry every prompt | **Fixed** (same class) |
| `changelog-consolidation-reminder` | Already `--dry-run` | OK |
| `branch-hygiene-check` | Deletes merged local branches (`git branch -d`) on prompt | Different class (designed KRL-18 action). Noted for KRL-61 review |
| `bug-scribe-*` (3) | Write bug docs when a `bug:` marker appears | Designed, marker-triggered; file shape unverified (KRL-61) |
| `import-path-autofix`, `test-file-scaffold` | Edit the edited file / create its test | Designed, same-file scope |

Found 1 additional instance of the defect class (fix-spiral-detector).

Remaining (not fixed here): the Claude export's command matcher is a substring
grep, so the changelog hook still *prints* a draft for commands that merely
mention `git commit`. Harmless after this fix; tracked as a KRL-61 note.

## Regression Tests

| Test | Type | Status |
|------|------|--------|
| `test_changelog_draft.sh` BUG-002: Kiro hook only drafts (--dry-run) | Negative | Pass |
| `test_changelog_draft.sh` BUG-002: generated Claude hook only drafts | Negative | Pass |
| `test_changelog_draft.sh` BUG-002: merge commits not listed | Negative | Pass |
| `test_changelog_draft.sh` BUG-002: write mode adds no `##` heading | Negative | Pass |
| `test_changelog_draft.sh` --dry-run leaves the changelog untouched | Positive | Pass |
| `test_changelog_draft.sh` write mode groups feat under Added, keeps curated entries | Positive | Pass |
| `test_changelog_draft.sh` no commits since last update -> OK, no write | Edge | Pass |
| `test_fix_spiral_hook.sh` two prompts in one spiral log one entry | Negative | Pass |
| `test_fix_spiral_hook.sh` third prompt adds nothing | Negative | Pass |
| `test_fix_spiral_hook.sh` warning still shown every prompt | Positive | Pass |
| `test_fix_spiral_hook.sh` fewer than 3 fix commits -> OK, no entry | Edge | Pass |

RED: 4/7 and 2/4 failed before the fix (`logs/test_changelog_draft-red.log`,
`logs/test_fix_spiral_hook-red.log`). GREEN: 7/7 and 4/4; all four unit suites
pass (39 tests); shellcheck clean.
