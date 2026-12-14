#!/usr/bin/env bash
# Refuse a commit in this public repository unless both the author and the
# committer use one of the addresses below. A machine may keep another address
# in its global Git configuration (for example a work address); set this
# repository's own with: git config user.email <allowed address>
set -euo pipefail

allowed=(
  ba0918@users.noreply.github.com
  pub.dev.delusions@gmail.com
)

email_of() {
  # "Name <email> 1700000000 +0900" -> email
  local ident
  ident=$(git var "$1")
  ident=${ident#*<}
  printf '%s\n' "${ident%%>*}"
}

status=0
for role in AUTHOR COMMITTER; do
  email=$(email_of "GIT_${role}_IDENT")
  ok=false
  for candidate in "${allowed[@]}"; do
    [[ "$email" == "$candidate" ]] && ok=true
  done
  if ! "$ok"; then
    printf 'error: the commit %s address %s is not allowed in this repository\n' "${role,,}" "$email" >&2
    status=1
  fi
done

if [[ "$status" -ne 0 ]]; then
  printf 'Set an allowed address for this repository: git config user.email <address>\n' >&2
  printf 'Allowed: %s\n' "${allowed[*]}" >&2
fi
exit "$status"
