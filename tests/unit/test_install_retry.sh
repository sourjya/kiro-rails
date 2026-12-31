#!/usr/bin/env bash
# test_install_retry.sh - install.sh retries downloads and lists failures at the end (KRL-112).
#
# Why: a fresh push can miss the GitHub CDN for a moment. install.sh used plain
# `curl -fsSL` with no retry, so one failed request skipped a file with a mid-stream
# warning that scrolled past. This test runs install.sh against the local tree
# (KIRO_RAILS_BASE_URL=file://...) with a fake `curl` first on PATH. The fake logs
# its arguments, fails for one chosen file, and hands every other call to real curl.
# Checked: every download passes `--retry 2 --retry-delay 1`; one failed file does
# not abort the install; the end of the output names the failed file and says to
# re-run; a clean install prints no failure summary.
#
# Usage: bash tests/unit/test_install_retry.sh   Exit: 0 all pass, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP_BASE="${KIROCREW_SCRATCH:-${TMPDIR:-/tmp}}"
WORK="$(mktemp -d "$TMP_BASE/install-retry.XXXXXX")"
trap '[ -d "$WORK" ] && rm -rf -- "$WORK"' EXIT

PASSED=0
FAILED=0
check() {
  if [ "$2" = "0" ]; then PASSED=$((PASSED + 1)); echo "  PASS  $1"
  else FAILED=$((FAILED + 1)); echo "  FAIL  $1 -- $3"; fi
}

REAL_CURL="$(command -v curl)" || { echo "  FAIL  curl not found"; exit 1; }
FAIL_FILE="scripts/git-hooks/pre-push"
mkdir -p "$WORK/bin"

# Fake curl: logs one line of args per call to $CURL_LOG; exits 22 (curl's HTTP
# error code) when the URL ends with $CURL_FAIL; otherwise runs the real curl.
cat > "$WORK/bin/curl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "\$CURL_LOG"
if [ -n "\${CURL_FAIL:-}" ]; then
  for a in "\$@"; do case "\$a" in *"/\$CURL_FAIL") exit 22 ;; esac; done
fi
exec "$REAL_CURL" "\$@"
EOF
chmod +x "$WORK/bin/curl"

# run_install DIR FAIL - install into a fresh DIR, failing FAIL (empty = none).
# Runs a throwaway copy of install.sh: its self-cleanup deletes the script it ran
# from when the install directory is not a git repo, which would remove the repo's own copy.
run_install() {
  mkdir -p "$1"
  cp "$ROOT/install.sh" "$1.install.sh"
  (cd "$1" && CURL_LOG="$1.curl" CURL_FAIL="$2" KIRO_RAILS_BASE_URL="file://$ROOT" \
    PATH="$WORK/bin:$PATH" bash "$1.install.sh" </dev/null >"$1.out" 2>&1)
}

echo "test_install_retry.sh"

# 1. One file fails: install still finishes, summary at the end names it.
D="$WORK/fail"
run_install "$D" "$FAIL_FILE"; RC=$?
check "one failed download does not abort the install (exit 0)" "$([ "$RC" = 0 ] && echo 0 || echo 1)" "rc=$RC; $(tail -5 "$D.out")"

NO_RETRY="$(grep -c -v -- '--retry 2 --retry-delay 1' "$D.curl")"
check "every curl call passes --retry 2 --retry-delay 1" "$([ "$NO_RETRY" = 0 ] && echo 0 || echo 1)" \
  "$NO_RETRY call(s) without it, e.g. $(grep -v -- '--retry 2 --retry-delay 1' "$D.curl" | head -1)"

# The summary comes after the "Done!" line, so it cannot scroll past mid-stream.
TAIL="$(sed -n '/^Done!/,$p' "$D.out")"
if printf '%s' "$TAIL" | grep -q "$FAIL_FILE" && printf '%s' "$TAIL" | grep -qi 're-run'; then r=0; else r=1; fi
check "failed file listed after Done! with a re-run hint" "$r" "tail: $(printf '%s' "$TAIL" | tail -6)"

if printf '%s' "$TAIL" | grep -qE '1 file\(s\) failed'; then r=0; else r=1; fi
check "summary gives the failed-file count" "$r" "tail: $(printf '%s' "$TAIL" | tail -6)"

# 2. Clean install: no failure summary, no warnings.
D="$WORK/clean"
run_install "$D" ""; RC=$?
if [ "$RC" = 0 ] && ! grep -qiE 'failed to download|could not download' "$D.out"; then r=0; else r=1; fi
check "clean install prints no failure summary" "$r" "rc=$RC; $(grep -iE 'fail|could not' "$D.out" | head -3)"

echo "passed=$PASSED failed=$FAILED"
[ "$FAILED" -eq 0 ]
