#!/usr/bin/env bash
#
# Run DeepSeek Harness (dsh) from a checkout of the shiguredo fork, optionally
# updating and rebuilding it first.
#
# The fork is published only as source, and its branch is rebased onto
# upstream and force-pushed, so `git pull` cannot follow it. --check fetches
# the branch and moves the local branch to the fetched commit, but only when
# the checkout holds no uncommitted changes and no commits of its own. It then
# runs `pnpm install --frozen-lockfile` and `pnpm run build` when the checked
# out commit has not been built yet.
#
# Usage: bash scripts/dsh-fork.sh [--check] [dsh arguments...]
#   With no dsh arguments it runs `dsh web`.
#
# The built CLI (apps/cli/lib/bin.js) runs in the caller's directory, because
# dsh takes its working directory from process.cwd(). Node is the one mise
# resolves inside the checkout, so a .mise.local.toml there can select a newer
# Node than the global one. The commit last built is recorded in
# <git dir>/dsh-fork-built.
#
# Overrides:
#   DSH_FORK_DIR     checkout to use (default: <ghq root>/github.com/shiguredo/deepseek-harness)
#   DSH_FORK_REMOTE  remote to fetch from (default: origin)
#   DSH_FORK_BRANCH  branch to follow (default: shiguredo)

set -euo pipefail

log() { printf 'dsh-fork: %s\n' "$*" >&2; }
die() {
	log "$*"
	exit 1
}

default_dir() {
	local root
	root="$(ghq root 2>/dev/null || true)"
	printf '%s/github.com/shiguredo/deepseek-harness\n' "${root:-${HOME}/ghq}"
}

REPO="${DSH_FORK_DIR:-$(default_dir)}"
REMOTE="${DSH_FORK_REMOTE:-origin}"
BRANCH="${DSH_FORK_BRANCH:-shiguredo}"
CLI="${REPO}/apps/cli/lib/bin.js"

check=0
if [ "${1:-}" = "--check" ]; then
	check=1
	shift
fi

git_() { git -C "${REPO}" "$@"; }

git_ rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
	die "${REPO} is not a git checkout; clone it with: ghq get shiguredo/deepseek-harness"

MARKER="$(git_ rev-parse --absolute-git-dir)/dsh-fork-built"

update() {
	local current head prev new
	current="$(git_ symbolic-ref --quiet --short HEAD)" ||
		die "HEAD is detached in ${REPO}; check out ${BRANCH} first"
	[ "${current}" = "${BRANCH}" ] ||
		die "${REPO} is on branch ${current}, expected ${BRANCH}"
	[ -z "$(git_ status --porcelain --untracked-files=no)" ] ||
		die "${REPO} has uncommitted changes; commit or stash them first"

	head="$(git_ rev-parse HEAD)"
	prev="$(git_ rev-parse --verify --quiet "refs/remotes/${REMOTE}/${BRANCH}" || true)"
	log "fetching ${REMOTE}/${BRANCH}"
	git_ fetch --quiet "${REMOTE}" "+refs/heads/${BRANCH}:refs/remotes/${REMOTE}/${BRANCH}"
	new="$(git_ rev-parse "refs/remotes/${REMOTE}/${BRANCH}")"

	if [ "${head}" = "${new}" ]; then
		log "already at ${new:0:10}"
	elif git_ merge-base --is-ancestor HEAD "${new}"; then
		git_ merge --quiet --ff-only "${new}"
		log "fast-forwarded ${BRANCH} from ${head:0:10} to ${new:0:10}"
	elif [ -n "${prev}" ] && [ "${head}" = "${prev}" ]; then
		# Upstream rewrote the branch, and HEAD was exactly the old remote
		# commit, so no local commit is lost by following it.
		git_ switch --quiet --force-create "${BRANCH}" "${new}"
		log "${REMOTE}/${BRANCH} was rewritten; moved ${BRANCH} from ${head:0:10} to ${new:0:10} (the old commit stays in the reflog)"
	else
		die "${BRANCH} has commits that are not on ${REMOTE}/${BRANCH}; move them to another branch first"
	fi
}

build() {
	local head built
	head="$(git_ rev-parse HEAD)"
	built="$(cat "${MARKER}" 2>/dev/null || true)"
	if [ "${built}" = "${head}" ] && [ -f "${CLI}" ]; then
		log "build is up to date (${head:0:10})"
		return
	fi
	rm -f "${MARKER}"
	log "installing dependencies"
	(cd "${REPO}" && mise exec -- pnpm install --frozen-lockfile)
	log "building ${head:0:10}"
	(cd "${REPO}" && mise exec -- pnpm run build)
	printf '%s\n' "${head}" >"${MARKER}"
}

if [ "${check}" -eq 1 ]; then
	update
	build
fi

[ -f "${CLI}" ] || die "${CLI} not found; build it with --check"
if [ "${check}" -eq 0 ] && [ "$(cat "${MARKER}" 2>/dev/null || true)" != "$(git_ rev-parse HEAD)" ]; then
	log "warning: the build does not match the checked out commit; rebuild it with --check"
fi

NODE="$(mise -C "${REPO}" which node)" || die "mise could not resolve node in ${REPO}"
if [ "$#" -eq 0 ]; then
	set -- web
fi
exec "${NODE}" "${CLI}" "$@"
