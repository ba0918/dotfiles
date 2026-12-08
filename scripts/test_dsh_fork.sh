#!/usr/bin/env bash
#
# Test harness for scripts/dsh-fork.sh (run dsh from the shiguredo fork,
# following a force-pushed branch with --check).
#
# The fork is replaced by a local bare repository and its clone, and mise,
# pnpm and node by stand-ins that record their calls, so nothing is fetched,
# installed or built.
#
# Usage: bash scripts/test_dsh_fork.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${ROOT}/scripts/dsh-fork.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

pass=0
fail=0

check() {
	local desc="$1"
	local cond="$2"
	if eval "${cond}"; then
		pass=$((pass + 1))
		printf 'PASS: %s\n' "${desc}"
	else
		fail=$((fail + 1))
		printf 'FAIL: %s\n' "${desc}" >&2
	fi
}

if [ ! -f "${SCRIPT}" ]; then
	printf 'FAIL: %s does not exist\n' "${SCRIPT}" >&2
	exit 1
fi

# --- stand-ins -------------------------------------------------------------------

mkdir -p "${TMP}/bin"
# mise: `exec -- pnpm ...` runs the pnpm stand-in, `-C <dir> which node`
# prints the node stand-in.
cat >"${TMP}/bin/mise" <<SH
#!/usr/bin/env bash
if [ "\$1" = "-C" ] && [ "\$3" = "which" ]; then
	printf '%s\n' "${TMP}/bin/node"
	exit 0
fi
if [ "\$1" = "exec" ] && [ "\$2" = "--" ]; then
	shift 2
	exec "\$@"
fi
exit 9
SH
# pnpm: records the call; `run build` writes the CLI unless asked to fail.
cat >"${TMP}/bin/pnpm" <<SH
#!/usr/bin/env bash
printf 'pnpm %s\n' "\$*" >>"${TMP}/calls"
if [ "\$*" = "run build" ]; then
	[ -n "\${FAIL_BUILD:-}" ] && exit 4
	mkdir -p apps/cli/lib
	printf 'built\n' >apps/cli/lib/bin.js
fi
exit 0
SH
cat >"${TMP}/bin/node" <<SH
#!/usr/bin/env bash
printf 'node %s | cwd=%s\n' "\$*" "\$PWD" >>"${TMP}/calls"
SH
chmod +x "${TMP}/bin/mise" "${TMP}/bin/pnpm" "${TMP}/bin/node"

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

UPSTREAM="${TMP}/upstream.git"
WORK="${TMP}/work"
REPO="${TMP}/repo"
CALLER="${TMP}/caller"
mkdir -p "${CALLER}"

# A fresh fork: one commit on branch shiguredo, cloned into REPO with a built CLI.
reset_fork() {
	rm -rf "${UPSTREAM}" "${WORK}" "${REPO}"
	git init --quiet --bare --initial-branch=shiguredo "${UPSTREAM}"
	git init --quiet --initial-branch=shiguredo "${WORK}"
	printf 'lib/\n' >"${WORK}/.gitignore"
	printf 'v1\n' >"${WORK}/file"
	git -C "${WORK}" add .gitignore file
	git -C "${WORK}" commit --quiet -m v1
	git -C "${WORK}" remote add origin "${UPSTREAM}"
	git -C "${WORK}" push --quiet origin shiguredo
	git clone --quiet --branch shiguredo "${UPSTREAM}" "${REPO}"
	mkdir -p "${REPO}/apps/cli/lib"
	printf 'built\n' >"${REPO}/apps/cli/lib/bin.js"
	git -C "${REPO}" rev-parse HEAD >"${REPO}/.git/dsh-fork-built"
}

upstream_commit() {
	printf '%s\n' "$1" >"${WORK}/file"
	git -C "${WORK}" commit --quiet -am "$1"
	git -C "${WORK}" push --quiet origin shiguredo
}

upstream_rewrite() {
	printf '%s\n' "$1" >"${WORK}/file"
	git -C "${WORK}" commit --quiet --amend -am "$1"
	git -C "${WORK}" push --quiet --force origin shiguredo
}

run() {
	: >"${TMP}/calls"
	set +e
	OUT="$(cd "${CALLER}" && PATH="${TMP}/bin:/usr/bin:/bin" DSH_FORK_DIR="${REPO}" \
		FAIL_BUILD="${FAIL_BUILD:-}" bash "${SCRIPT}" "$@" 2>&1)"
	RC=$?
	set -e
	CALLS="$(cat "${TMP}/calls")"
}

head_of() { git -C "$1" rev-parse "${2:-HEAD}"; }
marker() { cat "${REPO}/.git/dsh-fork-built" 2>/dev/null || true; }

CLI="${REPO}/apps/cli/lib/bin.js"

# --- launch without --check --------------------------------------------------------

reset_fork
run
check "no arguments runs dsh web" '[ "${RC}" -eq 0 ] && [ "${CALLS}" = "node ${CLI} web | cwd=${CALLER}" ]'

run --profile web --no-open
check "arguments are passed through to dsh" '[ "${RC}" -eq 0 ] && [ "${CALLS}" = "node ${CLI} --profile web --no-open | cwd=${CALLER}" ]'

rm -f "${CLI}"
run
check "a missing build fails and points at --check" '[ "${RC}" -ne 0 ] && [ -z "${CALLS}" ] && [[ "${OUT}" == *"--check"* ]]'

reset_fork
printf 'stale\n' >"${REPO}/.git/dsh-fork-built"
run
check "a stale build still launches, with a warning" '[ "${RC}" -eq 0 ] && [[ "${CALLS}" == node* ]] && [[ "${OUT}" == *"warning"* ]]'

run_missing() {
	set +e
	OUT="$(PATH="${TMP}/bin:/usr/bin:/bin" DSH_FORK_DIR="${TMP}/nowhere" bash "${SCRIPT}" 2>&1)"
	RC=$?
	set -e
}
run_missing
check "a missing checkout fails with the clone command" '[ "${RC}" -ne 0 ] && [[ "${OUT}" == *"ghq get shiguredo/deepseek-harness"* ]]'

# --- --check: nothing new ----------------------------------------------------------

reset_fork
run --check
check "--check with no upstream change and a current build skips install and build" \
	'[ "${RC}" -eq 0 ] && [ "${CALLS}" = "node ${CLI} web | cwd=${CALLER}" ]'

reset_fork
rm -f "${REPO}/.git/dsh-fork-built"
run --check
check "--check builds a commit that was never built" \
	'[ "${RC}" -eq 0 ] && [ "${CALLS}" = "pnpm install --frozen-lockfile
pnpm run build
node ${CLI} web | cwd=${CALLER}" ] && [ "$(marker)" = "$(head_of "${REPO}")" ]'

# --- --check: upstream moved -------------------------------------------------------

reset_fork
upstream_commit v2
run --check --no-open
check "--check fast-forwards, rebuilds and launches with the arguments" \
	'[ "${RC}" -eq 0 ] && [ "$(head_of "${REPO}")" = "$(head_of "${UPSTREAM}" shiguredo)" ] && [ "${CALLS}" = "pnpm install --frozen-lockfile
pnpm run build
node ${CLI} --no-open | cwd=${CALLER}" ] && [ "$(marker)" = "$(head_of "${REPO}")" ]'

reset_fork
upstream_rewrite v1-rebased
run --check
check "--check follows a force-pushed branch when HEAD was the old remote commit" \
	'[ "${RC}" -eq 0 ] && [ "$(head_of "${REPO}")" = "$(head_of "${UPSTREAM}" shiguredo)" ] && [[ "${CALLS}" == *"pnpm run build"* ]] && [ "$(git -C "${REPO}" rev-parse --abbrev-ref "shiguredo@{upstream}")" = "origin/shiguredo" ]'

# --- --check: refuses to lose local work ------------------------------------------

reset_fork
printf 'mine\n' >"${REPO}/mine"
git -C "${REPO}" add mine
git -C "${REPO}" commit --quiet -m mine
local_head="$(head_of "${REPO}")"
upstream_rewrite v1-rebased
run --check
check "--check refuses when the branch has local commits" \
	'[ "${RC}" -ne 0 ] && [ "$(head_of "${REPO}")" = "${local_head}" ] && [ -z "${CALLS}" ]'

reset_fork
upstream_commit v2
printf 'edited\n' >"${REPO}/file"
run --check
check "--check refuses on uncommitted changes" \
	'[ "${RC}" -ne 0 ] && [ "$(cat "${REPO}/file")" = "edited" ] && [ -z "${CALLS}" ]'

reset_fork
git -C "${REPO}" switch --quiet -c other
run --check
check "--check refuses on another branch" '[ "${RC}" -ne 0 ] && [[ "${OUT}" == *"expected shiguredo"* ]] && [ -z "${CALLS}" ]'

reset_fork
printf 'untracked\n' >"${REPO}/scratch.txt"
run --check
check "untracked files do not block --check" '[ "${RC}" -eq 0 ]'

# --- --check: build failure --------------------------------------------------------

reset_fork
upstream_commit v2
FAIL_BUILD=1 run --check
check "a failed build stops before launching and leaves no build record" \
	'[ "${RC}" -ne 0 ] && [[ "${CALLS}" != *node* ]] && [ -z "$(marker)" ]'

FAIL_BUILD='' run --check
check "the next --check after a failed build builds again" \
	'[ "${RC}" -eq 0 ] && [[ "${CALLS}" == *"pnpm run build"* ]] && [ "$(marker)" = "$(head_of "${REPO}")" ]'

printf '\n%d passed, %d failed\n' "${pass}" "${fail}"
[ "${fail}" -eq 0 ]
