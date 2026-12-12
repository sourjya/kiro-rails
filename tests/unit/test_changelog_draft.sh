#!/usr/bin/env bash
# test_changelog_draft.sh - regression tests for BUG-002 / KRL-76.
#
# Why: the `changelog-maintenance` hook ran scripts/changelog-draft.sh in write
# mode before every commit. Exported to Claude Code (PreToolUse on any command
# mentioning `git commit` or `git-commit-push.sh`), it wrote a "## <date> — Draft"
# block into CHANGELOG.md each time; the block duplicated curated entries, listed
# merge commits, broke the heading structure, and was swept into commits.
#
# These tests pin the fixed behaviour:
#   - the hook (Kiro source and generated Claude settings) only drafts (--dry-run);
#   - --dry-run never touches the changelog;
#   - merge commits are not listed;
#   - write mode (explicit manual use) adds no new `##` heading;
#   - write mode still groups conventional commits (feat -> Added).
#
# Each script test runs in a throwaway git repo with an isolated git config.
# Usage: bash tests/unit/test_changelog_draft.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/changelog-draft.sh"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-changelog-draft.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0

# check NAME RESULT DETAIL - record one assertion (RESULT 0 = pass).
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

# new_repo NAME - repo with a committed changelog, then a feat commit and a
# merge commit after it. Sets REPO.
new_repo() {
  REPO="$WORK/$1"
  mkdir -p "$REPO/docs/changelogs" "$REPO/scripts"
  export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
  printf '[user]\n\tname = Test\n\temail = test@example.invalid\n[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
  git -C "$REPO" init -q
  cp "$SCRIPT" "$REPO/scripts/changelog-draft.sh"
  printf '# Changelog\n\n## Unreleased\n\n### Fixed\n\n- curated entry\n\n## 2026-01-01 - v0.1.0\n\n- old\n' > "$REPO/docs/changelogs/CHANGELOG.md"
  git -C "$REPO" add -A && git -C "$REPO" commit -q -m "docs: changelog"
  git -C "$REPO" checkout -q -b feat/x
  echo a > "$REPO/a.txt"; git -C "$REPO" add a.txt; git -C "$REPO" commit -q -m "feat(X-1): add a"
  git -C "$REPO" checkout -q main
  git -C "$REPO" merge -q --no-ff feat/x -m "Merge pull request #9 from someone/feat/x"
}

echo "test_changelog_draft.sh - script: $SCRIPT"

# ── Hook configuration (negative: these failed before the fix) ────────────────
HOOK_CMD="$(tr -d '\n' < "$ROOT/.kiro/hooks/changelog-maintenance.kiro.hook" | grep -oE '"command"[[:space:]]*:[[:space:]]*"[^"]*"')"
if printf '%s' "$HOOK_CMD" | grep -q -- 'changelog-draft.sh --dry-run'; then r=0; else r=1; fi
check "BUG-002: Kiro changelog-maintenance hook only drafts (--dry-run)" "$r" "command: $HOOK_CMD"

if grep -q 'git-commit-push' "$ROOT/.claude/settings.json" \
   && ! grep -E 'git-commit-push' "$ROOT/.claude/settings.json" | grep -q 'changelog-draft.sh || echo OK' \
   && grep -q 'changelog-draft.sh --dry-run' "$ROOT/.claude/settings.json"; then r=0; else r=1; fi
check "BUG-002: generated Claude hook only drafts (--dry-run)" "$r" "see .claude/settings.json changelog entry"

# ── Script behaviour ──────────────────────────────────────────────────────────
new_repo dryrun
BEFORE="$(md5sum < "$REPO/docs/changelogs/CHANGELOG.md")"
OUT="$(cd "$REPO" && bash scripts/changelog-draft.sh --dry-run 2>&1)"
if [ "$(md5sum < "$REPO/docs/changelogs/CHANGELOG.md")" = "$BEFORE" ]; then r=0; else r=1; fi
check "BUG-002: --dry-run leaves the changelog untouched" "$r" "file changed"

if ! printf '%s' "$OUT" | grep -q 'Merge pull request'; then r=0; else r=1; fi
check "BUG-002: merge commits are not listed in the draft" "$r" "draft: $(printf '%s' "$OUT" | tr '\n' '|')"

new_repo write
H_BEFORE="$(grep -c '^## ' "$REPO/docs/changelogs/CHANGELOG.md")"
(cd "$REPO" && bash scripts/changelog-draft.sh > /dev/null 2>&1)
H_AFTER="$(grep -c '^## ' "$REPO/docs/changelogs/CHANGELOG.md")"
if [ "$H_AFTER" = "$H_BEFORE" ]; then r=0; else r=1; fi
check "BUG-002: write mode adds no new ## heading" "$r" "## headings before=$H_BEFORE after=$H_AFTER"

if grep -q '^- add a$' "$REPO/docs/changelogs/CHANGELOG.md" \
   && awk '/^### Added/{f=1} f && /^- add a$/{found=1} END{exit !found}' "$REPO/docs/changelogs/CHANGELOG.md" \
   && grep -q '^- curated entry$' "$REPO/docs/changelogs/CHANGELOG.md"; then r=0; else r=1; fi
check "write mode groups feat under Added and keeps curated entries" "$r" "$(sed -n 1,20p "$REPO/docs/changelogs/CHANGELOG.md" | tr '\n' '|')"

# No commits since the last changelog change -> OK, nothing written.
REPO="$WORK/nochange"; mkdir -p "$REPO/docs/changelogs" "$REPO/scripts"
git -C "$REPO" init -q; cp "$SCRIPT" "$REPO/scripts/changelog-draft.sh"
printf '# Changelog\n\n## Unreleased\n' > "$REPO/docs/changelogs/CHANGELOG.md"
git -C "$REPO" add -A && git -C "$REPO" commit -q -m "docs: changelog"
BEFORE="$(md5sum < "$REPO/docs/changelogs/CHANGELOG.md")"
OUT="$(cd "$REPO" && bash scripts/changelog-draft.sh 2>&1)"
if [ "$OUT" = "OK" ] && [ "$(md5sum < "$REPO/docs/changelogs/CHANGELOG.md")" = "$BEFORE" ]; then r=0; else r=1; fi
check "no commits since last update -> OK and no write" "$r" "out=$OUT"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
