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

# A stand-in for agentic-connector 0.5.0: records its arguments and input, answers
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

for product in claude opencode dsh agy codex; do
  grep -qx "messaging enable $product" "$WORK/args" || {
    echo "FAIL: messaging was not enabled for $product" >&2
    exit 1
  }
done
if FAKE_MESSAGE_FAILURE=opencode FAKE_STATUS=unchanged apply > "$WORK/out" 2>&1; then
  echo 'FAIL: messaging setup failure was ignored' >&2
  exit 1
fi
echo 'PASS: messaging is enabled for all five products and setup failures propagate'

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

# The real seat definitions. Each check counts what it looked at, so an empty or
# misread seats.json fails instead of passing with nothing checked.
REAL="$ROOT/ai/agentic-connector/seats.json"
CONFIG="$ROOT/mise/config.toml"
POLICY='@DOTFILES@/ai/kakoi/policy/readonly-workspace.toml'

count=$(jq 'length' "$REAL")
if [[ "$count" -eq 0 ]]; then
  echo 'FAIL: seats.json has no seats' >&2
  exit 1
fi

bad=$(jq -r '.[] | select((.profiles | keys) != ["implement", "investigate", "review"]) | .name' "$REAL")
if [[ -n "$bad" ]]; then
  echo "FAIL: seats without exactly review, investigate and implement: $bad" >&2
  exit 1
fi

bad=$(jq -r '.[] | .name as $n | .profiles as $p
  | ["investigate", "implement"][]
  | select([$p[.].history, $p[.].quota, $p[.].permission] != [$p.review.history, $p.review.quota, $p.review.permission])
  | "\($n).\(.)"' "$REAL")
if [[ -n "$bad" ]]; then
  echo "FAIL: profiles whose history, quota or permission differ from review: $bad" >&2
  exit 1
fi
echo "PASS: all $count seats have review, investigate and implement on the same history and quota"

# Only the arguments before the first `--` belong to kakoi; the agent's own
# `--profile` (DSH) comes after it.
kakoi_args='(.args | (index("--") // length) as $end | .[:$end])'
checked=$(jq --arg policy "$POLICY" "[.[].profiles.investigate | select($kakoi_args | index(\$policy))] | length" "$REAL")
if [[ "$checked" -ne "$count" ]]; then
  echo "FAIL: $((count - checked)) investigate profiles lack the read-only workspace policy" >&2
  exit 1
fi
bad=$(jq -r --arg policy "$POLICY" '.[] | select(.profiles.implement.args | index($policy)) | .name' "$REAL")
if [[ -n "$bad" ]]; then
  echo "FAIL: implement profiles with the read-only workspace policy: $bad" >&2
  exit 1
fi
echo "PASS: every investigate profile is read-only on the workspace and no implement profile is"

names=$(jq -r ".[].profiles[] | select(.command == \"kakoi\") | $kakoi_args as \$a
  | range(0; \$a | length) as \$i | select(\$a[\$i] == \"--profile\") | \$a[\$i + 1]" "$REAL" | sort -u)
if [[ -z "$names" ]]; then
  echo 'FAIL: no kakoi profile is referenced by seats.json' >&2
  exit 1
fi
n=0
while IFS= read -r name; do
  if [[ ! -f "$ROOT/ai/kakoi/profile/$name.toml" ]]; then
    echo "FAIL: kakoi profile $name has no ai/kakoi/profile/$name.toml" >&2
    exit 1
  fi
  if ! grep -qF "\"~/.config/kakoi/profile/$name.toml\" = { source = \"../ai/kakoi/profile/$name.toml\", mode = \"template\" }" "$CONFIG"; then
    echo "FAIL: kakoi profile $name is not distributed by [dotfiles] in mise/config.toml" >&2
    exit 1
  fi
  n=$((n + 1))
done <<< "$names"
echo "PASS: all $n kakoi profiles the seats use exist and are distributed"

# DSH's own shell sandbox hides kakoi's command guards, so the work profiles turn
# it off with an overlay; review keeps it.
WORK_PATCH='@HOME@/.dsh/acp-patches/work.yml'
dsh=$(jq '[.[] | select(.agent == "deepseek-harness")] | length' "$REAL")
if [[ "$dsh" -eq 0 ]]; then
  echo 'FAIL: seats.json has no DSH seat' >&2
  exit 1
fi
bad=$(jq -r --arg p "$WORK_PATCH" '.[] | select(.agent == "deepseek-harness") | .name as $n
  | .profiles | to_entries[]
  | select((.value.args | index($p) != null) != (.key != "review"))
  | "\($n).\(.key)"' "$REAL")
if [[ -n "$bad" ]]; then
  echo "FAIL: DSH profiles that disagree with the rule (work overlay on investigate and implement only): $bad" >&2
  exit 1
fi

# Every DSH patch a seat passes is a file in ai/dsh/acp-patches distributed by [dotfiles].
patches=$(jq -r '.[].profiles[].args as $a | range(0; $a | length) as $i
  | select($a[$i] == "--patch") | $a[$i + 1]
  | select(startswith("@HOME@/.dsh/acp-patches/")) | ltrimstr("@HOME@/.dsh/acp-patches/")' "$REAL" | sort -u)
n=0
while IFS= read -r file; do
  [[ -n "$file" ]] || continue
  if [[ ! -f "$ROOT/ai/dsh/acp-patches/$file" ]]; then
    echo "FAIL: DSH patch $file has no ai/dsh/acp-patches/$file" >&2
    exit 1
  fi
  if ! grep -qF "\"~/.dsh/acp-patches/$file\" = { source = \"../ai/dsh/acp-patches/$file\", mode = \"template\" }" "$CONFIG"; then
    echo "FAIL: DSH patch $file is not distributed by [dotfiles] in mise/config.toml" >&2
    exit 1
  fi
  n=$((n + 1))
done <<< "$patches"
if [[ "$n" -eq 0 ]]; then
  echo 'FAIL: no DSH patch under ~/.dsh/acp-patches is referenced by seats.json' >&2
  exit 1
fi
echo "PASS: DSH work profiles drop DSH's sandbox, review keeps it, and all $n patches are distributed"
