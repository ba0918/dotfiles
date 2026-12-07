#!/usr/bin/env bash
#
# Bring the user-scope rule skills in line with ai/apm/apm.yml: follow the
# unpinned entries to their latest state, hold the pinned ones at their pin.
#
# `apm update -g --yes` without package names does not hold a pin. For an entry
# written as `owner/repo#<commit>` it looks for a newer release tag upstream,
# rewrites the hash in apm.yml and deploys that release. So the update is given
# the unpinned entries by name, and `apm install -g` then deploys everything
# else at the commit the manifest and the lock name.
#
# Usage: bash scripts/apm-sync.sh
#
# Skills under development on this machine can be linked to their checkout
# instead (as ~/.claude/skills/<name> -> the checkout's skill directory). List
# their manifest entries, one per line, in the machine-local file
# ~/.config/dotfiles/apm-dev-skills. Those entries are left out of the update,
# and apm runs against a copy of ~/.apm/apm.yml without them, which is put back
# afterwards; apm itself refuses to deploy through a symlinked skill directory.
#
# Overrides (testing):
#   APM_SYNC_MANIFEST   manifest to read in place of ai/apm/apm.yml
#   APM_SYNC_DEV_LIST   dev list to read in place of ~/.config/dotfiles/apm-dev-skills
#   APM_HOME            apm's own variable; its apm.yml is the manifest apm reads

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="${APM_SYNC_MANIFEST:-${ROOT}/ai/apm/apm.yml}"
DEV_LIST="${APM_SYNC_DEV_LIST:-${XDG_CONFIG_HOME:-${HOME}/.config}/dotfiles/apm-dev-skills}"
DEPLOYED="${APM_HOME:-${HOME}/.apm}/apm.yml"

if [ ! -f "${MANIFEST}" ]; then
	echo "error: apm manifest not found: ${MANIFEST}" >&2
	exit 1
fi

# The entries of dependencies.apm, one per line, without the list marker and
# without a trailing comment. The regexes stay POSIX: mawk is the default awk
# on Debian and Ubuntu.
entries() {
	awk '
		/^dependencies:/ { in_deps = 1; next }
		/^[^[:space:]#]/ { in_deps = 0; in_apm = 0 }
		in_deps && /^  apm:/ { in_apm = 1; next }
		in_apm && /^[[:space:]]*(#.*)?$/ { next }
		in_apm && /^    -[[:space:]]+/ {
			sub(/^    -[[:space:]]+/, "")
			sub(/[[:space:]]+#.*$/, "")
			sub(/[[:space:]]+$/, "")
			print
			next
		}
		in_apm { in_apm = 0 }
	' "${MANIFEST}"
}

# Entries of the dev list, without comments and blank lines.
dev=()
if [ -f "${DEV_LIST}" ]; then
	while IFS= read -r line; do
		line="${line%%[[:space:]]#*}"
		case "${line}" in "#"*) continue ;; esac
		line="$(printf '%s' "${line}" | awk '{ $1 = $1; print }')"
		[ -n "${line}" ] && dev+=("${line}")
	done < "${DEV_LIST}"
fi

is_dev() {
	local d
	for d in "${dev[@]}"; do
		[ "${d}" = "$1" ] && return 0
	done
	return 1
}

all_entries="$(entries)"

# A dev list entry that is not in the manifest is a typo or a stale line, and
# would silently leave the skill it meant to cover deployed by apm.
for d in "${dev[@]}"; do
	if ! grep -qxF -- "${d}" <<<"${all_entries}"; then
		echo "error: ${DEV_LIST} lists ${d}, which is not in ${MANIFEST}" >&2
		exit 1
	fi
done

unpinned=()
total=0
while IFS= read -r entry; do
	[ -n "${entry}" ] || continue
	total=$((total + 1))
	is_dev "${entry}" && continue
	case "${entry}" in
		*"#"*) ;;
		*) unpinned+=("${entry}") ;;
	esac
done <<<"${all_entries}"

# A manifest that yields nothing is a broken manifest or a broken parser, and
# must not pass as "nothing to do".
if [ "${total}" -eq 0 ]; then
	echo "error: no dependencies.apm entries found in ${MANIFEST}" >&2
	exit 1
fi

# Run apm against the deployed manifest without the dev entries, and put the
# original back however the run ends, so mise sees the file it rendered.
if [ "${#dev[@]}" -gt 0 ]; then
	backup="$(mktemp)"
	cp "${DEPLOYED}" "${backup}"
	trap 'cp "${backup}" "${DEPLOYED}"; rm -f "${backup}"' EXIT
	printf '%s\n' "${dev[@]}" | awk '
		NR == FNR { skip[$0] = 1; next }
		/^dependencies:/ { in_deps = 1; print; next }
		/^[^[:space:]#]/ { in_deps = 0; in_apm = 0 }
		in_deps && /^  apm:/ { in_apm = 1; print; next }
		in_apm && /^    -[[:space:]]+/ {
			e = $0
			sub(/^    -[[:space:]]+/, "", e)
			sub(/[[:space:]]+#.*$/, "", e)
			sub(/[[:space:]]+$/, "", e)
			if (e in skip) next
			print
			next
		}
		in_apm && !/^[[:space:]]*(#.*)?$/ { in_apm = 0 }
		{ print }
	' - "${backup}" > "${DEPLOYED}"
fi

# Never call update without names: that form moves the pins.
if [ "${#unpinned[@]}" -gt 0 ]; then
	apm update -g --yes "${unpinned[@]}"
fi

apm install -g
