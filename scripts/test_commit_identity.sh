#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$ROOT/scripts/check-commit-identity.sh"
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
git -C "$WORK" init -q

check() {
  # git var refuses to report an identity without a name, and a CI runner has none configured.
  (cd "$WORK" && env -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_EMAIL \
    GIT_AUTHOR_NAME=test GIT_COMMITTER_NAME=test "$@" bash "$CHECK")
}

check GIT_AUTHOR_EMAIL=ba0918@users.noreply.github.com GIT_COMMITTER_EMAIL=ba0918@users.noreply.github.com
echo 'PASS: the allowed address as author and committer passes'

for pair in "someone@example.com ba0918@users.noreply.github.com" "ba0918@users.noreply.github.com someone@example.com"; do
  read -r author committer <<< "$pair"
  if check GIT_AUTHOR_EMAIL="$author" GIT_COMMITTER_EMAIL="$committer" 2> "$WORK/err"; then
    echo "FAIL: $author / $committer was accepted" >&2
    exit 1
  fi
  grep -q 'someone@example.com is not allowed' "$WORK/err"
done
echo 'PASS: another address as author or committer is refused'
