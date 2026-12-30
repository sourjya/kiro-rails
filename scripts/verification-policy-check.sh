#!/usr/bin/env bash
# verification-policy-check.sh - check that a verification policy file is one the
# verification runner would accept (task 57; schema owned by the runner, TRP-97).
#
# Why this exists: Kiro Rails owns what the policy profiles say (which tier needs which
# evidence origin, how old evidence may be) and ships `.tracepulse/verification-policy.json`
# as a template. The verification runner owns the schema and rejects a bad file. This
# script is an independent implementation of that schema and of the rules the schema
# cannot express (schemas/README.md in the runner repo), so a file Kiro Rails ships or a
# project edits is caught before the runner silently refuses it. It is written in jq so
# it adds no dependency.
#
# Conformance: tests/unit/test_verification_policy_check.sh runs it against the runner's
# published fixtures (vendored in tests/fixtures/verification-policy/) and must accept
# exactly the valid ones.
#
# Usage: scripts/verification-policy-check.sh FILE
# Exit:  0 valid; 1 invalid (each broken rule printed, one per line); 2 usage error.
set -uo pipefail

# Conforms to the runner's policy schema 1.1 (fixtures pinned in
# tests/fixtures/verification-policy/SOURCE.txt). Readers accept any 1.x minor version.
# Limits from the runner's schema README. Keep in sync with tests/fixtures/verification-policy/SOURCE.txt.
MAX_BYTES=65536

FILE="${1:-}"
if [ -z "$FILE" ]; then echo "usage: $0 FILE" >&2; exit 2; fi
if [ ! -f "$FILE" ]; then echo "RESULT: ERROR file not found: $FILE" >&2; exit 2; fi
command -v jq >/dev/null 2>&1 || { echo "RESULT: ERROR jq is required" >&2; exit 2; }

if [ "$(wc -c <"$FILE")" -gt "$MAX_BYTES" ]; then
  echo "invalid: file is over $MAX_BYTES bytes"; echo "RESULT: INVALID $FILE"; exit 1
fi
if ! jq -e . "$FILE" >/dev/null 2>&1; then
  echo "invalid: not valid JSON"; echo "RESULT: INVALID $FILE"; exit 1
fi

# The rules, as one jq program that prints one line per broken rule. Fail closed:
# unknown fields, values and categories are errors, never ignored.
ERRORS="$(jq -r '
  def cats: ["tracked_content","untracked_content","ignored_declared_inputs","lockfiles",
             "installed_dependencies","workspace_links","built_artifacts","toolchain",
             "environment","secrets","platform","external_state"];
  def unique_list($name; $p): if ($p | length) != ($p | unique | length) then "\($name): duplicate entries" else empty end;
  def str($v): ($v | type) == "string";
  def int($v): ($v | type) == "number" and ($v | floor) == $v;
  def catlist($name; $v; $min):
    if ($v | type) != "array" then "\($name): must be an array"
    elif ($v | length) < $min then "\($name): must list at least \($min) category"
    else ( ($v[] | select((str(.) | not) or ((. as $c | cats | index($c)) == null)) | "\($name): unknown category \(.|tojson)"),
           unique_list($name; $v) ) end;
  def profile($i):
    . as $p | "profile[\($i)]" as $at |
    if type != "object" then "\($at): must be an object" else
    ( (keys - ["id","tier","match","class","required_exact","allow_absent","origin_required","max_age_hours","reuse"])[] | "\($at): unknown field \(.)" ),
    ( (["id","tier","match","class","required_exact","origin_required","max_age_hours","reuse"] - keys)[] | "\($at): missing field \(.)" ),
    ( if has("id") and ((str(.id) | not) or ((.id | test("^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")) | not)) then "\($at): bad id" else empty end ),
    ( if has("tier") and ((["V0","V1","V2","V3","V4"] | index($p.tier)) == null) then "\($at): unknown tier \(.tier|tojson)" else empty end ),
    ( if has("class") and ((["hermetic","unknown"] | index($p.class)) == null) then "\($at): unknown class \(.class|tojson)" else empty end ),
    ( if has("origin_required") and ((["local","ci","reviewer"] | index($p.origin_required)) == null) then "\($at): unknown origin_required \(.origin_required|tojson)" else empty end ),
    ( if has("reuse") and ((["off","exact"] | index($p.reuse)) == null) then "\($at): unknown reuse \(.reuse|tojson)" else empty end ),
    ( if has("max_age_hours") and ((int(.max_age_hours) | not) or .max_age_hours < 1 or .max_age_hours > 168) then "\($at): max_age_hours must be an integer from 1 to 168" else empty end ),
    ( if has("required_exact") then catlist("\($at).required_exact"; .required_exact; 1) else empty end ),
    ( if has("allow_absent") then catlist("\($at).allow_absent"; .allow_absent; 0) else empty end ),
    # Schema 1.1: allow_absent only relaxes categories the profile requires, so every
    # entry must also be in required_exact (an extra entry would silently do nothing).
    ( if has("allow_absent") and has("required_exact") and ((.allow_absent | type) == "array") and ((.required_exact | type) == "array")
      then (.required_exact as $req | .allow_absent[] | . as $c | select(($req | index($c)) == null)
            | "\($at).allow_absent: \(.|tojson) is not in required_exact")
      else empty end ),
    ( if has("match") then
        ( .match as $m |
          if ($m | type) != "object" then "\($at).match: must be an object" else
          ( ($m | keys - ["argv_prefix","allow_filters"])[] | "\($at).match: unknown field \(.)" ),
          ( (["argv_prefix","allow_filters"] - ($m | keys))[] | "\($at).match: missing field \(.)" ),
          ( if ($m | has("allow_filters")) and (($m.allow_filters | type) != "boolean") then "\($at).match.allow_filters: must be true or false" else empty end ),
          ( if ($m | has("argv_prefix")) then
              ( if ($m.argv_prefix | type) != "array" or ($m.argv_prefix | length) < 1 or ($m.argv_prefix | length) > 16
                then "\($at).match.argv_prefix: must be an array of 1 to 16 strings"
                else ($m.argv_prefix[] | select((str(.) | not) or (length < 1) or (length > 128)) | "\($at).match.argv_prefix: each element is a string of 1 to 128 chars") end )
            else empty end )
          end )
      else empty end ),
    # Policy rules the schema cannot express (runner schemas/README.md):
    ( if (.tier == "V2" or .tier == "V3") and (.origin_required == "local") then "\($at): tier \(.tier) needs origin_required ci or reviewer" else empty end ),
    ( if .tier == "V4" and .reuse != "off" then "\($at): tier V4 must have reuse off (V4 never reuses)" else empty end )
    end;

  if type != "object" then "top level must be an object" else
  ( (keys - ["schema_version","profiles"])[] | "unknown top-level field \(.)" ),
  ( (["schema_version","profiles"] - keys)[] | "missing top-level field \(.)" ),
  ( if has("schema_version") then
      ( if (str(.schema_version) | not) or ((.schema_version | test("^[0-9]+\\.[0-9]+$")) | not) then "schema_version must be MAJOR.MINOR"
        elif (.schema_version | split(".")[0]) != "1" then "schema_version major \(.schema_version | split(".")[0]) is not supported (only 1)"
        else empty end )
    else empty end ),
  ( if has("profiles") then
      ( if (.profiles | type) != "array" then "profiles must be an array"
        elif (.profiles | length) > 100 then "at most 100 profiles"
        else ( (.profiles | to_entries[] | .key as $i | .value | profile($i)),
               ( [.profiles[] | objects | .id] | unique_list("profile ids"; .) ) ) end )
    else empty end )
  end
' "$FILE" 2>&1)"
JQ_RC=$?

if [ "$JQ_RC" -ne 0 ]; then
  echo "RESULT: ERROR checker failed: $ERRORS" >&2; exit 2
fi
if [ -n "$ERRORS" ]; then
  printf 'invalid: %s\n' "$ERRORS" | sed '2,$s/^/invalid: /' | sed 's/^invalid: invalid: /invalid: /'
  echo "RESULT: INVALID $FILE"; exit 1
fi
echo "RESULT: VALID $FILE"
exit 0
