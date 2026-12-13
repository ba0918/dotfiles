#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPLY="$ROOT/ai/agentic-connector/apply-seats"
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin"
mkdir -p -- "$BIN"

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

# A stand-in for `agentic-connector serve`: records what it was sent and answers
# every tools/call with the status in FAKE_STATUS (or an error when it is "error").
cat > "$BIN/agentic-connector" <<'FAKE'
#!/usr/bin/env bash
if [[ "$1" == setup ]]; then
  printf '%s\n' "$*" >> "$FAKE_SETUP_LOG"
  [[ "${FAKE_SETUP:-ok}" == ok ]] && { echo unchanged; exit 0; }
  echo conflict; exit 0
fi
[[ "$1" == serve ]] || exit 64
tee "$FAKE_LOG" | jq -c --unbuffered --arg status "$FAKE_STATUS" '
  select(.id != null)
  | if .method == "initialize" then {jsonrpc: "2.0", id, result: {}}
    elif $status == "error" then {jsonrpc: "2.0", id, result: {isError: true, content: [{type: "text", text: "boom"}]}}
    elif $status == "missing" and .id == 3 then empty
    else {jsonrpc: "2.0", id, result: {isError: false, content: [{type: "text", text: ($status | tojson)}]}} end'
FAKE
chmod +x "$BIN/agentic-connector"

apply() {
  PATH="$BIN:/usr/bin:/bin" HOME=/home/tester MISE_DATA_DIR="$WORK/mise" FAKE_LOG="$WORK/sent.jsonl" FAKE_SETUP_LOG="$WORK/setup.log" \
    AGENTIC_SEATS_FILE="$seats" AGENTIC_SEATS_TIMEOUT=2 bash "$APPLY"
}

FAKE_STATUS=updated apply > "$WORK/out"
jq -se --arg dot "$ROOT" '
  [.[] | select(.method == "tools/call")] as $calls
  | ($calls | length) == 2
  and ($calls | all(.params.name == "register" and .params.arguments.update == true))
  and $calls[0].params.arguments.profiles.review.args == ["/home/tester/bin/node", ($dot + "/policy.toml")]
  and $calls[1].params.arguments.name == "two"
' "$WORK/sent.jsonl" >/dev/null
grep -qx 'agentic-connector seat one: updated' "$WORK/out"
grep -qx 'agentic-connector seat two: updated' "$WORK/out"
echo 'PASS: every seat is registered with update and the home and repo paths filled in'

grep -qx 'setup claude user' "$WORK/setup.log"
echo 'PASS: Claude Code is connected to the connector before the seats are registered'

FAKE_SETUP=conflict FAKE_STATUS=unchanged apply > "$WORK/out" 2> "$WORK/err"
grep -q 'warning: agentic-connector setup claude user' "$WORK/err"
grep -qx 'agentic-connector seat two: unchanged' "$WORK/out"
echo 'PASS: a conflicting MCP entry is reported and the seats are still registered'

for status in error conflict missing; do
  if FAKE_STATUS=$status apply > /dev/null 2>&1; then
    echo "FAIL: a $status answer was accepted" >&2
    exit 1
  fi
done
echo 'PASS: an error, an unexpected status or a missing answer fails the run'

rm -- "$BIN/agentic-connector"
apply > "$WORK/out"
grep -q 'not installed' "$WORK/out"
echo 'PASS: without agentic-connector the run is skipped'
