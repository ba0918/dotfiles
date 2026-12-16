#!/usr/bin/env bash
# Test harness for scripts/unlink-stale-dir.sh: a path that an older layout
# deployed as a symlink to a directory of the repo, and that [dotfiles] now
# fills file by file, must become free for a real directory again.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${ROOT}/scripts/unlink-stale-dir.sh"
TMP="$(mktemp -d)"
trap 'rm -rf -- "${TMP}"' EXIT

REPO="${TMP}/repo"
mkdir -p "${REPO}/pkg" "${TMP}/elsewhere" "${TMP}/home"
echo keep > "${REPO}/pkg/file"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

# A link into the repo, written through a relative segment as mise writes it.
ln -s "${REPO}/sub/../pkg" "${TMP}/home/stale"
bash "${SCRIPT}" "${REPO}" "${TMP}/home/stale"
[ ! -e "${TMP}/home/stale" ] && [ ! -L "${TMP}/home/stale" ] || fail 'a symlink into the repo was left in place'
[ "$(cat "${REPO}/pkg/file")" = keep ] || fail 'the link target in the repo was touched'
echo 'PASS: a symlink into the repo is removed and its target is kept'

mkdir -p "${TMP}/home/real"
echo keep > "${TMP}/home/real/file"
bash "${SCRIPT}" "${REPO}" "${TMP}/home/real"
[ "$(cat "${TMP}/home/real/file")" = keep ] || fail 'a real directory was changed'
echo 'PASS: a real directory is left alone'

bash "${SCRIPT}" "${REPO}" "${TMP}/home/missing"
echo 'PASS: a missing path is accepted'

ln -s "${TMP}/elsewhere" "${TMP}/home/foreign"
if bash "${SCRIPT}" "${REPO}" "${TMP}/home/foreign" 2> "${TMP}/err"; then
	fail 'a symlink outside the repo was accepted'
fi
[ -L "${TMP}/home/foreign" ] || fail 'a symlink outside the repo was removed'
grep -q "${TMP}/home/foreign" "${TMP}/err" || fail 'the refusal does not name the path'
echo 'PASS: a symlink outside the repo is refused and kept'

# A name that only shares the repo path as a prefix is not inside the repo.
mkdir -p "${REPO}-other"
ln -s "${REPO}-other" "${TMP}/home/lookalike"
if bash "${SCRIPT}" "${REPO}" "${TMP}/home/lookalike" 2> /dev/null; then
	fail 'a symlink to a sibling of the repo was accepted'
fi
[ -L "${TMP}/home/lookalike" ] || fail 'a symlink to a sibling of the repo was removed'
echo 'PASS: a symlink to a sibling directory sharing the prefix is refused'
