#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$ROOT/scripts/check-commit-identity.sh"
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
git -C "$WORK" init -q

check() {
  (cd "$WORK" && env -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_EMAIL "$@" bash "$CHECK")
}

check GIT_AUTHOR_EMAIL=ba0918@users.noreply.github.com GIT_COMMITTER_EMAIL=pub.dev.delusions@gmail.com
echo 'PASS: allowed author and committer addresses pass'

for pair in "someone@example.com ba0918@users.noreply.github.com" "ba0918@users.noreply.github.com someone@example.com"; do
  read -r author committer <<< "$pair"
  if check GIT_AUTHOR_EMAIL="$author" GIT_COMMITTER_EMAIL="$committer" 2> "$WORK/err"; then
    echo "FAIL: $author / $committer was accepted" >&2
    exit 1
  fi
  grep -q 'someone@example.com is not allowed' "$WORK/err"
done
echo 'PASS: another address as author or committer is refused'
