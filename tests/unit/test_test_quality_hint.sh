#!/usr/bin/env bash
# test_test_quality_hint.sh - Lacuna Part C / C1 (task 219).
#
# The shipped .kiro/hooks/test-quality-hint.json is read, its command is executed
# with a fake `lacuna` on PATH (Lacuna is a separate repo and is not installed in
# CI), and the two required behaviours are checked: a test with no assertion
# prints a hint, a correct test prints nothing. Also checked: the hook never
# blocks, is silent when Lacuna is absent, and its matcher only selects tests.
#
# Usage: bash tests/unit/test_test_quality_hint.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOOK="$ROOT/.kiro/hooks/test-quality-hint.json"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/test-quality-hint.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

P="$WORK/proj"
mkdir -p "$P/scripts/lib" "$P/tests/unit" "$WORK/bin" "$WORK/nolacuna"
cp "$ROOT/scripts/lib/hook-input.sh" "$P/scripts/lib/"

# Fake lacuna: prints one hint when the scanned file has no assertion. It reads
# the same flags the real CLI documents, so a wrong flag in the hook fails here.
cat > "$WORK/bin/lacuna" <<'EOF'
#!/usr/bin/env bash
FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) FILE="${2:-}"; shift 2 ;;
    --format|--max-hints) shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$FILE" ] && [ -f "$FILE" ] || exit 0
grep -qE 'assert|expect\(' "$FILE" && exit 0
printf 'LQ-01 %s: test has no assertion\n' "$FILE"
printf 'Full report: .lacuna/findings.json\n'
exit 0
EOF
chmod +x "$WORK/bin/lacuna"

# A PATH with the tools hook-input.sh needs but no lacuna, for the absent case.
for b in bash cat jq; do p="$(command -v "$b" 2>/dev/null)" && ln -sf "$p" "$WORK/nolacuna/$b"; done

printf 'def test_blank():\n    pass\n' > "$P/tests/unit/test_no_assert.py"
printf 'def test_ok():\n    assert_eq(1, 1)\n' > "$P/tests/unit/test_ok.py"

CMD="$(jq -r '.hooks[0].action.command' "$HOOK")"
EVENT_NO_ASSERT="{\"hook_event_name\":\"PostFileSave\",\"file_path\":\"$P/tests/unit/test_no_assert.py\"}"
EVENT_OK="{\"hook_event_name\":\"PostFileSave\",\"file_path\":\"$P/tests/unit/test_ok.py\"}"

OUT="$(cd "$P" && printf '%s' "$EVENT_NO_ASSERT" | PATH="$WORK/bin:/usr/bin:/bin" bash -c "$CMD" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && printf '%s' "$OUT" | grep -q 'LQ-01'; then r=0; else r=1; fi
check "no-assertion test prints a Lacuna hint and exits 0" "$r" "rc=$RC out=$OUT"

OUT="$(cd "$P" && printf '%s' "$EVENT_OK" | PATH="$WORK/bin:/usr/bin:/bin" bash -c "$CMD" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then r=0; else r=1; fi
check "correct test prints nothing and exits 0" "$r" "rc=$RC out=$OUT"

OUT="$(cd "$P" && printf '%s' "$EVENT_NO_ASSERT" | PATH="$WORK/nolacuna" bash -c "$CMD" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then r=0; else r=1; fi
check "Lacuna absent -> silent, exit 0" "$r" "rc=$RC out=$OUT"

# KRL-113: when Lacuna itself fails (exit 2: bad install, no files checked, crash)
# the hook must say so in one line, not look like a clean file, and still exit 0.
mkdir -p "$WORK/broken"
printf '#!/usr/bin/env bash\necho "lacuna: internal error" >&2\nexit 2\n' > "$WORK/broken/lacuna"
chmod +x "$WORK/broken/lacuna"
OUT="$(cd "$P" && printf '%s' "$EVENT_OK" | PATH="$WORK/broken:/usr/bin:/bin" bash -c "$CMD" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ "$(printf '%s\n' "$OUT" | grep -c .)" = 1 ] \
  && printf '%s' "$OUT" | grep -q "lacuna: scan failed (exit 2) on $P/tests/unit/test_ok.py"; then r=0; else r=1; fi
check "KRL-113: Lacuna exit 2 -> one 'scan failed' line, exit 0" "$r" "rc=$RC out=$OUT"

TRIGGER="$(jq -r '.hooks[0].trigger' "$HOOK")"
TIMEOUT="$(jq -r '.hooks[0].timeout' "$HOOK")"
if [ "$TRIGGER" = "PostFileSave" ] && [ "$TIMEOUT" = "10" ]; then r=0; else r=1; fi
check "PostFileSave trigger, 10s timeout" "$r" "trigger=$TRIGGER timeout=$TIMEOUT"

MATCHER="$(jq -r '.hooks[0].matcher' "$HOOK")"
matches() { printf '%s' "$1" | grep -qE "$MATCHER"; }
if matches "tests/unit/test_foo.py" && matches "/w/test/foo.py" \
  && matches "/w/src/foo.test.ts" && matches "foo.test.tsx" && matches "foo.spec.ts" \
  && ! matches "src/foo.py" && ! matches "src/foo.spec.tsx" && ! matches "contest/foo.py"; then
  r=0
else
  r=1
fi
check "matcher selects test dirs and *.test.ts/tsx/*.spec.ts only" "$r" "matcher=$MATCHER"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
