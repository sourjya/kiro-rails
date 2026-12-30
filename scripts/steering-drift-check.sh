#!/usr/bin/env bash
# steering-drift-check.sh - is this project's copy of the Kiro Rails steering still
# Kiro Rails' text? (task 89, downstream request A)
#
# Why this exists: installed projects keep their own copies of the managed steering
# files. A copy edited by hand stops receiving Kiro Rails fixes, silently: a downstream app's
# git-and-focus-discipline.md had drifted by 68 diff lines when a fix was needed. This
# compares each managed steering file with Kiro Rails upstream:
#   OK          same as the installed version and as upstream <ref>
#   DRIFTED     differs from the installed version: edited locally (move the change into
#               user-project-overrides.md or a project-only steering file, then upgrade)
#   BEHIND      same as the installed version, but upstream <ref> has a newer text (upgrade)
#   LOCAL-ONLY  not a Kiro Rails file (project-only steering); fine
# `user-project-overrides.md` is the one file projects are meant to edit; it is skipped.
#
# Usage: scripts/steering-drift-check.sh [--ref <upstream ref, default main>] [--no-latest] [--strict]
# Env:   KIRO_RAILS_RAW_BASE (default https://raw.githubusercontent.com/sourjya/kiro-rails);
#        a file:// base works too, which the tests use.
# Exit:  0 no drift (BEHIND is informational unless --strict); 1 DRIFTED (or BEHIND with
#        --strict); 2 cannot verify (no installed version, version not upstream, fetch error).
set -uo pipefail

BASE="${KIRO_RAILS_RAW_BASE:-https://raw.githubusercontent.com/sourjya/kiro-rails}"
LATEST="main" CHECK_LATEST=1 STRICT=0
# Seconds per download; the files are small, so a slow answer means something is wrong.
FETCH_TIMEOUT=20

while [ $# -gt 0 ]; do
  case "$1" in
    --ref) LATEST="${2:-}"; [ -n "$LATEST" ] || { echo "usage: --ref <ref>" >&2; exit 2; }; shift 2 ;;
    --no-latest) CHECK_LATEST=0; shift ;;
    --strict) STRICT=1; shift ;;
    *) echo "usage: $0 [--ref <ref>] [--no-latest] [--strict]" >&2; exit 2 ;;
  esac
done

[ -d .kiro/steering ] || { echo "cannot verify: no .kiro/steering here (run from the project root)" >&2; exit 2; }
[ -f .kiro/.kiro-rails-version ] || { echo "cannot verify: .kiro/.kiro-rails-version is missing (not installed by the Kiro Rails installer?)" >&2; exit 2; }
VER="$(tr -d ' \n\r' <.kiro/.kiro-rails-version)"
INSTALLED="v${VER#v}"
command -v curl >/dev/null 2>&1 || { echo "cannot verify: curl is required" >&2; exit 2; }
TMP="$(mktemp -d "${TMPDIR:-/tmp}/steering-drift.XXXXXX")" || exit 2
trap 'rm -rf -- "$TMP"' EXIT

# fetch REF NAME OUT: 0 found (written to OUT), 3 not in upstream, 2 could not fetch.
fetch() {
  local code rc
  code="$(curl -sS --max-time "$FETCH_TIMEOUT" -o "$3" -w '%{http_code}' "$BASE/$1/.kiro/steering/$2" 2>/dev/null)"; rc=$?
  if [ "$rc" -eq 0 ] && { [ "$code" = 200 ] || [ "$code" = 000 ]; }; then return 0; fi
  [ "$rc" -eq 37 ] && return 3                     # file:// base: no such file
  [ "$code" = 404 ] && return 3                    # http base: no such file
  return 2
}

echo "Comparing .kiro/steering with Kiro Rails $INSTALLED (installed)$([ "$CHECK_LATEST" -eq 1 ] && echo " and upstream $LATEST")"
found=0 drifted=0 behind=0 errors=0
for f in .kiro/steering/*.md; do
  [ -e "$f" ] || continue
  name="${f##*/}"
  [ "$name" = user-project-overrides.md ] && continue
  fetch "$INSTALLED" "$name" "$TMP/installed"; rc=$?
  if [ "$rc" -eq 3 ]; then printf '%-40s %s\n' "$name" "LOCAL-ONLY"; continue; fi
  if [ "$rc" -ne 0 ]; then printf '%-40s %s\n' "$name" "ERROR (could not fetch $INSTALLED)"; errors=1; continue; fi
  found=1
  if ! cmp -s "$f" "$TMP/installed"; then
    printf '%-40s %s\n' "$name" "DRIFTED (edited locally; see: diff <(curl -s $BASE/$INSTALLED/.kiro/steering/$name) $f)"
    drifted=1; continue
  fi
  if [ "$CHECK_LATEST" -eq 1 ]; then
    fetch "$LATEST" "$name" "$TMP/latest"; rc=$?
    if [ "$rc" -eq 0 ] && ! cmp -s "$f" "$TMP/latest"; then
      printf '%-40s %s\n' "$name" "BEHIND (upstream $LATEST has a newer text; upgrade Kiro Rails)"; behind=1; continue
    elif [ "$rc" -eq 2 ]; then
      printf '%-40s %s\n' "$name" "ERROR (could not fetch $LATEST)"; errors=1; continue
    fi
  fi
  printf '%-40s %s\n' "$name" "OK"
done

if [ "$found" -eq 0 ]; then
  echo "cannot verify: no managed steering file was found at $INSTALLED upstream (is the version right?)" >&2; exit 2
fi
[ "$errors" -eq 1 ] && { echo "cannot verify: some files could not be fetched" >&2; exit 2; }
[ "$drifted" -eq 1 ] && exit 1
[ "$STRICT" -eq 1 ] && [ "$behind" -eq 1 ] && exit 1
exit 0
