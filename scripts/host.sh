#!/usr/bin/env bash
# Detect WSL even in SSH sessions where Windows environment variables are absent.
set -euo pipefail

case "${1:-}" in
	is-wsl)
		release="$(uname -r)"
		case "${release,,}" in
			*microsoft*|*-wsl*) exit 0 ;;
			*) exit 1 ;;
		esac
		;;
	ubuntu-suite)
		# Only use the Ubuntu suites supported by the bundled sources.
		suite="$(sed -n 's/^UBUNTU_CODENAME=//p' "${DOTFILES_OS_RELEASE:-/etc/os-release}" | tr -d '"')"
		case "${suite}" in
			noble|resolute) echo "${suite}" ;;
			*) echo 'Expected Ubuntu 24.04 or 26.04.' >&2; exit 1 ;;
		esac
		;;
	*) echo 'Usage: host.sh is-wsl|ubuntu-suite' >&2; exit 2 ;;
esac
