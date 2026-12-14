#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPLY="$ROOT/ai/agentic-connector/apply-seats"
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin"
SHIMS="$WORK/mise/shims"
mkdir -p -- "$BIN" "$SHIMS"

seats="$WORK/seats.json"
cat > "$seats" <<'JSON'
[
  {"name": "one", "scope": "user", "agent": "a", "model": "m",
   "profiles": {"review": {"command": "kakoi",
     "args": ["@HOME@/bin/node", "@DOTFILES@/policy.toml"],
     "history": "h", "permission": "allow", "idle": 1, "total": 2}}},
  {"name": "two", "scope": "user", "agent": "b", "model": "m",
   "profiles": {"review": {"command": "kakoi", "args": [],
     "history": "h", "permission": "allow", "idle": 1, "total": 2}}}
]
JSON

# A stand-in for agentic-connector 0.3.0: records its arguments and input, answers
# setup with FAKE_SETUP and register with one line per seat carrying FAKE_STATUS.
cat > "$BIN/agentic-connector" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_ARGS"
case "$1" in
  messaging) [[ "$2" == enable && "$3" != "${FAKE_MESSAGE_FAILURE:-}" ]] ;;
  setup)
    echo "${FAKE_SETUP:-unchanged}"
    [[ "${FAKE_SETUP:-unchanged}" != conflict ]] ;;
  register)
    tee "$FAKE_INPUT" | jq -c --arg status "$FAKE_STATUS" '.[]
      | if $status == "error" then {name, error: "invalid_arguments"} else {name, status: $status} end'
    case "$FAKE_STATUS" in error|conflict) exit 1 ;; esac ;;
  *) exit 64 ;;
esac
FAKE
chmod +x "$BIN/agentic-connector"

apply() {
  PATH="$BIN:/usr/bin:/bin" HOME=/home/tester MISE_DATA_DIR="$WORK/mise" \
    FAKE_ARGS="$WORK/args" FAKE_INPUT="$WORK/input.json" \
    AGENTIC_SEATS_FILE="$seats" bash "$APPLY"
}

: > "$WORK/args"
FAKE_STATUS=updated apply > "$WORK/out"
jq -e --arg dot "$ROOT" '
  length == 2
  and .[0].profiles.review.args == ["/home/tester/bin/node", ($dot + "/policy.toml")]
  and .[1].name == "two"
' "$WORK/input.json" >/dev/null
grep -qx 'register --file - --update' "$WORK/args"
grep -qx 'agentic-connector seat one: updated' "$WORK/out"
grep -qx 'agentic-connector seat two: updated' "$WORK/out"
echo 'PASS: every seat is registered with update and the home and repo paths filled in'

for product in claude opencode dsh agy; do
  grep -qx "messaging enable $product" "$WORK/args" || {
    echo "FAIL: messaging was not enabled for $product" >&2
    exit 1
  }
done
if FAKE_MESSAGE_FAILURE=opencode FAKE_STATUS=unchanged apply > "$WORK/out" 2>&1; then
  echo 'FAIL: messaging setup failure was ignored' >&2
  exit 1
fi
echo 'PASS: messaging is enabled for all four products and setup failures propagate'

grep -qx 'setup claude user' "$WORK/args"
grep -qx 'setup dsh user' "$WORK/args"
: > "$WORK/args"
ln -s "$BIN/agentic-connector" "$SHIMS/agentic-connector"
FAKE_STATUS=unchanged apply > /dev/null
grep -qx "setup claude user --command $SHIMS/agentic-connector" "$WORK/args"
grep -qx "setup dsh user --command $SHIMS/agentic-connector" "$WORK/args"
rm -- "$SHIMS/agentic-connector"
echo 'PASS: Claude Code and DSH are connected through the mise shim when there is one'

FAKE_SETUP=conflict FAKE_STATUS=unchanged apply > "$WORK/out" 2> "$WORK/err"
grep -q 'warning: the existing claude entry was kept' "$WORK/err"
grep -qx 'agentic-connector seat two: unchanged' "$WORK/out"
echo 'PASS: a conflicting MCP entry is reported and the seats are still registered'

for status in error conflict; do
  if FAKE_STATUS=$status apply > "$WORK/out" 2>&1; then
    echo "FAIL: a $status answer was accepted" >&2
    exit 1
  fi
done
grep -q 'agentic-connector seat one: conflict' "$WORK/out"
echo 'PASS: an error or a conflict fails the run'

rm -- "$BIN/agentic-connector"
apply > "$WORK/out"
grep -q 'not installed' "$WORK/out"
echo 'PASS: without agentic-connector the run is skipped'
