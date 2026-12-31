#!/usr/bin/env bash
# Exercise the installed helper and opener without contacting a desktop.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/bin:$PATH"
mkdir -p "$HOME/.local/lib/dotfiles" "$tmp/bin"
host="$HOME/.local/lib/dotfiles/host.sh"
ln -s "$ROOT/scripts/host.sh" "$host"
opener="$ROOT/yazi/.config/yazi/open.sh"
printf '%s\n' '#!/bin/sh' 'echo "$TEST_KERNEL"' > "$tmp/bin/uname"
printf '%s\n' '#!/bin/sh' 'echo "win:$3"' > "$tmp/bin/wslpath"
for cmd in xdg-open explorer.exe; do
	printf '%s\n' '#!/bin/sh' 'echo "${0##*/} $# $1"' > "$tmp/bin/$cmd"
done
chmod +x "$tmp/bin/"*
path='/tmp/a dir/file name'
export TEST_KERNEL=6.6-microsoft-standard-WSL2
"$host" is-wsl
[[ "$("$opener" open "$path")" == "explorer.exe 1 win:$path" ]]
[[ "$("$opener" reveal "$path")" == "explorer.exe 1 /select,win:$path" ]]
echo 'PASS: WSL opens or selects a single translated path'

export TEST_KERNEL=6.17.0-generic
unset DISPLAY WAYLAND_DISPLAY
if "$host" is-wsl || "$opener" open "$path" 2>/dev/null; then
	echo 'FAIL: headless Linux attempted desktop integration' >&2
	exit 1
fi
[[ "$(DISPLAY=:0 "$opener" open "$path")" == "xdg-open 1 $path" ]]
[[ "$(WAYLAND_DISPLAY=wayland-0 "$opener" reveal "$path")" == 'xdg-open 1 /tmp/a dir' ]]
echo 'PASS: native Linux uses the desktop only when available'

export DOTFILES_OS_RELEASE="$tmp/os-release"
echo 'VERSION_CODENAME=trixie' > "$DOTFILES_OS_RELEASE"
if "$host" ubuntu-suite 2>/dev/null; then
	echo 'FAIL: non-Ubuntu source selection' >&2
	exit 1
fi
echo 'PASS: no fallback to Noble for unknown releases'
