#!/usr/bin/env bash
#
# Remove symlinks that an older layout of this repo deployed in place of a
# directory, so that [dotfiles] can create the real directory again.
#
# When a directory symlink is replaced by per-file [dotfiles] entries, mise
# does not remove the old link: it writes the files through it into the repo
# and reports them as applied. Tools then run in the repo instead of the
# intended directory (npm ci refuses a symlinked --prefix).
#
# Only a symlink whose target resolves inside the repo is removed; the target
# itself is never touched. A symlink pointing anywhere else is reported as an
# error and kept. Real directories and missing paths are left as they are.
#
# Usage: bash scripts/unlink-stale-dir.sh <repo-root> <path>...

set -euo pipefail

if [ "$#" -lt 2 ]; then
	echo 'usage: unlink-stale-dir.sh <repo-root> <path>...' >&2
	exit 2
fi

repo="$(realpath -- "$1")"
shift
status=0

for path in "$@"; do
	[ -L "${path}" ] || continue
	target="$(realpath -m -- "${path}")"
	case "${target}/" in
		"${repo}/"*)
			rm -- "${path}"
			echo "unlink-stale-dir: removed stale symlink ${path} -> ${target}"
			;;
		*)
			echo "unlink-stale-dir: ${path} is a symlink to ${target}, outside ${repo}; replace it with a real directory" >&2
			status=1
			;;
	esac
done

exit "${status}"
