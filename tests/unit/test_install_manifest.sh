#!/usr/bin/env bash
# test_install_manifest.sh - installer manifests ship every hook and what hooks need
# (BUG-004 / task 80 variant).
#
# Why: hooks moved to `.kiro/hooks/*.json` (Kiro CLI V3 ignores `.kiro.hook`).
# While fixing that, the installers were found to ship only 21 of 31 hooks and only
# 7 scripts, although hooks call more scripts (changelog-draft.sh, bug-scribe.sh,
# import-path-autofix.sh, ...) and those source scripts/lib/*.sh. In an installed
# project those hooks would call files that do not exist. This static contract
# test checks both installers against the repo.
#
# Usage: bash tests/unit/test_install_manifest.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1
PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

# managed_sh / managed_ps1 - entries of each installer's managed-file list.
managed_sh()  { sed -n '/^MANAGED_FILES=(/,/^)/p' install.sh | sed '1d;$d' | sed -E 's/^[[:space:]]+//' | grep -E '^[.a-zA-Z]'; }
managed_ps1() { sed -n '/^.ManagedFiles = @(/,/^)/p' install.ps1 | grep -oE '"[^"]+"' | tr -d '"'; }

# needed - every file an installed project needs for its hooks to run.
needed() {
  ls .kiro/hooks/*.json
  # scripts named in hook commands, plus the scripts/lib files they source
  grep -ohE 'scripts/[a-zA-Z0-9_/.-]+\.sh' .kiro/hooks/*.json | sort -u | while read -r s; do
    echo "$s"
    grep -ohE 'lib/[a-zA-Z0-9_-]+\.sh' "$s" 2>/dev/null | sed 's#^#scripts/#'
  done
}

echo "test_install_manifest.sh"
for inst in sh ps1; do
  LIST="$(managed_$inst | sort -u)"
  MISSING="$(needed | sort -u | comm -23 - <(printf '%s\n' "$LIST") | tr '\n' ' ')"
  if [ -z "$MISSING" ]; then r=0; else r=1; fi
  check "BUG-004: install.$inst ships every hook and every script/lib the hooks call" "$r" "missing: $MISSING"

  if ! printf '%s\n' "$LIST" | grep -q '\.kiro\.hook$'; then r=0; else r=1; fi
  check "BUG-004: install.$inst no longer installs legacy .kiro.hook files" "$r" "$(printf '%s\n' "$LIST" | grep '\.kiro\.hook$' | head -3 | tr '\n' ' ')"

  GONE="$(printf '%s\n' "$LIST" | while read -r f; do [ -e "$f" ] || echo "$f"; done | tr '\n' ' ')"
  if [ -z "$GONE" ]; then r=0; else r=1; fi
  check "install.$inst lists no file that is missing from the repo" "$r" "not in repo: $GONE"
done

# The legacy names an upgrade offers to remove must cover all 31 converted hooks.
# Compare each installer's legacy list, as a set, with the frozen list of legacy files
# that existed at v0.20.1. (Earlier this compared the count with the current hook count,
# which stopped holding once a hook was added that never had a .kiro.hook form, task 82.)
LEGACY_FIXTURE="tests/fixtures/legacy-kiro-hooks-v0.20.1.txt"
EXPECTED="$(grep -v '^#' "$LEGACY_FIXTURE" | sort)"
LEG_SH="$(sed -n '/^LEGACY_HOOK_FILES=(/,/^)/p' install.sh | grep -oE '[A-Za-z0-9._-]+\.kiro\.hook' | sort)"
LEG_PS="$(sed -n '/^.LegacyHookFiles = @(/,/^)/p' install.ps1 | grep -oE '[A-Za-z0-9._-]+\.kiro\.hook' | sort)"
N="$(printf '%s\n' "$EXPECTED" | grep -c .)"
if [ "$N" -eq 31 ] && [ "$LEG_SH" = "$EXPECTED" ] && [ "$LEG_PS" = "$EXPECTED" ]; then r=0; else r=1; fi
check "BUG-004: both installers know every legacy .kiro.hook name to offer for removal" "$r" \
  "frozen=$N sh_missing=$(comm -23 <(printf '%s\n' "$EXPECTED") <(printf '%s\n' "$LEG_SH") | tr '\n' ' ') ps1_missing=$(comm -23 <(printf '%s\n' "$EXPECTED") <(printf '%s\n' "$LEG_PS") | tr '\n' ' ')"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
