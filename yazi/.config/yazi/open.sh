#!/usr/bin/env bash
# Pass a single path to the host desktop. SSH-only sessions have no opener.
set -euo pipefail
action="${1:?expected open or reveal}"
target="${2:?missing path}"
if bash "$HOME/.local/lib/dotfiles/host.sh" is-wsl; then
	win="$(wslpath -w -- "$target")"
	if [[ "$action" == reveal ]]; then
		exec explorer.exe "/select,$win"
	fi
	exec explorer.exe "$win"
fi

if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] || ! command -v xdg-open >/dev/null; then
	echo 'No desktop opener available in this session.' >&2
	exit 1
fi
if [[ "$action" == reveal ]]; then
	target="$(dirname -- "$target")"
fi
exec xdg-open "$target"
