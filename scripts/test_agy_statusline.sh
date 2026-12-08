#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPLY="$ROOT/ai/antigravity/apply-statusline"
TEST_HOME=$(mktemp -d)
trap 'rm -rf -- "$TEST_HOME"' EXIT
dir="$TEST_HOME/.gemini/antigravity-cli"
target="$dir/settings.json"
command='run-if-present command claude-statusline --provider agy'

apply() {
  HOME="$TEST_HOME" bash "$APPLY" "$@"
}

apply --dry-run
test ! -e "$TEST_HOME/.gemini"
echo 'PASS: dry run does not create a settings directory'

apply
jq -e --arg command "$command" '.statusLine == {type: "command", command: $command, enabled: true, stack_with_default: true}' "$target" >/dev/null
echo 'PASS: a fresh profile gets the custom line alongside the built-in line'

before='{"model":"example","permissions":{"deny":["example"]},"statusLine":{"enabled":false,"padding":2,"stack_with_default":false}}'
printf '%s\n' "$before" > "$target"
apply --dry-run
test "$(< "$target")" = "$before"
apply
jq -e --argjson before "$before" --arg command "$command" '
  . == ($before | .statusLine += {type: "command", command: $command, enabled: true})
' "$target" >/dev/null
echo 'PASS: enabling preserves unrelated settings and existing layout choices'

before=$(jq -c . "$target")
printf '%s\n' "$before" > "$target"
apply
test "$(< "$target")" = "$before"
echo 'PASS: an already configured file is not rewritten'

for before in '{"statusLine":{"command":"other-renderer"}}' '{"statusLine":false}' '{not valid JSON' '{} {}'; do
  printf '%s\n' "$before" > "$target"
  if apply; then
    echo 'FAIL: refused configuration was accepted' >&2
    exit 1
  fi
  test "$(< "$target")" = "$before"
done
echo 'PASS: another command, malformed data and invalid settings are not overwritten'

mv -- "$target" "$dir/original.json"
ln -s original.json "$target"
if apply; then
  echo 'FAIL: symlinked settings were accepted' >&2
  exit 1
fi
test -L "$target"
test "$(< "$dir/original.json")" = '{} {}'
echo 'PASS: symlinked settings are left untouched'
