#!/usr/bin/env bash
#
# dotfiles bootstrap - one-shot setup for a fresh machine.
#
# Sets MISE_GLOBAL_CONFIG_FILE relative to this repo's location, trusts the
# config, and runs `mise bootstrap`, so the repo can live at any directory
# (clone location does not need to be fixed). After the first run, interactive
# fish shells pick up the same variable from config.fish.
#
# Bundled apt repos (apt/*.sources) are installed into /etc/apt/sources.list.d/
# if missing; this requires sudo and prompts for a password on a fresh machine.
#
# Usage:
#   ./bootstrap.sh            Apply packages, dotfiles, and tools
#   ./bootstrap.sh --dry-run  Show what would happen
#   ./bootstrap.sh --help     Show this help

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Scan every argument, not just the first. `mise bootstrap` accepts subcommands
# before its flags (e.g. `bootstrap.sh dotfiles --dry-run`), and treating that as
# a real run would let the destructive post-steps below execute during a dry run.
DRY_RUN=false
for arg in "$@"; do
	case "${arg}" in
		--help|-h)
			sed -n '2,16p' "${BASH_SOURCE[0]}"
			exit 0
			;;
		--dry-run)
			DRY_RUN=true
			;;
	esac
done

suite="$(bash "${REPO_ROOT}/scripts/host.sh" ubuntu-suite)"
APT_SOURCES_DIR="${BOOTSTRAP_APT_SOURCES_DIR:-/etc/apt/sources.list.d}"

# Install bundled apt repos (apt/*.sources) into /etc/apt/sources.list.d/.
install_apt_repos() {
	local repo updated=false
	for repo in "${REPO_ROOT}"/apt/*.sources; do
		[ -e "${repo}" ] || continue
		# Resolute already carries fish 4. Never mix Noble packages into it.
		if [[ "${repo}" == *-noble.sources && "${suite}" != noble ]]; then
			continue
		fi
		# A repo already registered under another file name (a docker.list or
		# mise.list written by hand from the vendor's docs) must not be added a
		# second time: apt then warns about duplicate targets on every update.
		uri_host="$(sed -n 's|^URIs:[[:space:]]*[a-z]*://\([^/[:space:]]*\).*|\1|p' "${repo}" | head -1)"
		if [ -n "${uri_host}" ] && grep -rlq -- "${uri_host}" "${APT_SOURCES_DIR}/" 2>/dev/null; then
			continue
		fi
		if [ ! -e "${APT_SOURCES_DIR}/$(basename "${repo}")" ]; then
			echo "apt: installing $(basename "${repo}")"
			if [ "${DRY_RUN}" = false ]; then
				sudo cp "${repo}" "${APT_SOURCES_DIR}/"
				updated=true
			fi
		fi
	done
	if [ "${updated}" = true ]; then
		echo "apt: updating package lists"
		sudo apt-get update
	fi
}

install_apt_repos

# Dotfile templates depend on MISE_GLOBAL_CONFIG_ROOT pointing at this repo, so
# both variables are always set from REPO_ROOT here. An inherited value from
# another clone is silently replaced; say so, because the surprising outcome is a
# user who edited one checkout and saw another one applied.
if [ -n "${MISE_GLOBAL_CONFIG_ROOT:-}" ] && [ "${MISE_GLOBAL_CONFIG_ROOT}" != "${REPO_ROOT}" ]; then
	echo "bootstrap: overriding inherited MISE_GLOBAL_CONFIG_ROOT (${MISE_GLOBAL_CONFIG_ROOT}) with ${REPO_ROOT}" >&2
fi

export MISE_GLOBAL_CONFIG_FILE="${REPO_ROOT}/mise/config.toml"
# Resolves {{ config_root }} in the global config so dotfile templates render
# with repo-root paths (used by ai/opencode/opencode.json instructions).
export MISE_GLOBAL_CONFIG_ROOT="${REPO_ROOT}"

# NOTE: the invariant "MISE_GLOBAL_CONFIG_ROOT == repo root" cannot be violated
# from here — it is enforced by the two lines above. It is checked for real in
# mise/config.toml's [bootstrap.hooks.pre-dotfiles], which also covers the case
# that matters: `mise bootstrap` invoked directly, without this wrapper.

mise trust "${MISE_GLOBAL_CONFIG_FILE}"

mise bootstrap "$@"

# Clipboard2path service: unit / wl-paste wrapper はツールの init が生成する。
# fish hook は dotfiles 管理なので --no-hook（冪等 — 再実行しても既存は上書き）。
if [ "${DRY_RUN}" = false ] && bash "${REPO_ROOT}/scripts/host.sh" is-wsl; then
	mise x github:ba0918/clipboard2path-wsl -- clipboard2path-wsl init --no-hook || \
		clipboard2path-wsl init --no-hook || \
		echo "bootstrap: warning: clipboard2path initialization failed (continuing)" >&2
fi

# Devbox global: .devbox/（生成物）が無い新規マシンでは config.fish の
# `devbox global shellenv --init-hook | source` が .hooks.sh 不在で失敗する。
# ここで事前に環境を再生成しておく（冪等 — 最新なら何もしない）。
if [ "${DRY_RUN}" = false ]; then
	mise x aqua:jetify-com/devbox -- devbox global shellenv --init-hook -r >/dev/null || \
		echo "bootstrap: warning: devbox initialization failed (continuing)" >&2
fi

# Aikido Safe Chain: npm/yarn/pnpm/bun/pip 等のパッケージマネージャをラップし、
# マルウェア検知と最小リリース年齢（デフォルト 48h）を適用する。
# config.fish 側は "$HOME/.safe-chain/..." が存在する場合のみ source する。
#
# 検証チェーン（末端のバイナリまで固定される）:
#   1. SAFE_CHAIN_SHA256 で installer スクリプト自体を検証する
#   2. その installer は VERSION を自身に埋め込んでおり、追加の取得をしない
#   3. installer がプラットフォーム別バイナリの sha256 を焼き込んで検証する
# ゆえに 1 の照合が通れば導入されるバイナリまで一意に決まる。
# 版を上げるときは SAFE_CHAIN_VERSION と SAFE_CHAIN_SHA256 を必ず同時に更新すること。
#
# 未導入でも失敗しても全体は止めない（開発機のブートストラップを塞がないため）。
SAFE_CHAIN_VERSION="1.5.29"
SAFE_CHAIN_SHA256="e9bfa05430bca0efcf26e5a0f06d09b9da8cc21de2e0ffab03f512dde649ebbe"

# An install that reports another version is replaced as well: installing only
# when the binary is absent left existing machines on the version they first
# got, however far the pin above moved. An install whose version cannot be read
# counts as another version, so the pin wins on doubt.
safe_chain_at_pinned_version() {
	[ -x "$HOME/.safe-chain/bin/safe-chain" ] || return 1
	local output
	output=$("$HOME/.safe-chain/bin/safe-chain" --version 2>/dev/null) || return 1
	[[ $output == *"version: ${SAFE_CHAIN_VERSION}"* ]]
}

# The installer ends with `safe-chain setup`, which appends
#   source <home>/.safe-chain/scripts/init-fish.fish # Safe-chain Fish initialization script
# to ~/.config/fish/config.fish. That file is a link into this repository, so
# the line lands in the working tree: a duplicate of the guarded `source` the
# repository already carries, with an absolute home path in it. Every line
# carrying the installer's trailing comment is dropped again. The content is
# written back through the link, so the link itself is never replaced by a
# regular file.
strip_safe_chain_fish_line() {
	local config="$HOME/.config/fish/config.fish"
	local marker='# Safe-chain Fish initialization script'
	local kept
	[ -f "${config}" ] || return 0
	grep -qF -- "${marker}" "${config}" || return 0
	kept="$(mktemp)"
	# grep -v exits 1 when nothing is left to print; an empty result is valid.
	grep -vF -- "${marker}" "${config}" > "${kept}" || true
	cat "${kept}" > "${config}"
	rm -f "${kept}"
}

if [ "${DRY_RUN}" = false ] && ! safe_chain_at_pinned_version; then
	echo "safe-chain: installing v${SAFE_CHAIN_VERSION}"

	# mktemp: a fixed /tmp path is attacker-predictable on a shared host, and the
	# file is executed right after the checksum passes.
	SAFE_CHAIN_INSTALLER="$(mktemp)"
	trap 'rm -f "${SAFE_CHAIN_INSTALLER}"' EXIT

	if curl -fsSL "https://github.com/AikidoSec/safe-chain/releases/download/${SAFE_CHAIN_VERSION}/install-safe-chain.sh" -o "${SAFE_CHAIN_INSTALLER}" \
		&& echo "${SAFE_CHAIN_SHA256}  ${SAFE_CHAIN_INSTALLER}" | sha256sum -c - >/dev/null 2>&1; then
		# The installer honours an inherited SAFE_CHAIN_VERSION, which would both
		# select a different release than the one this checksum pins and switch the
		# Linux build from linuxstatic to linux. Clear it so the pin is the only
		# thing deciding what gets installed.
		if ! env -u SAFE_CHAIN_VERSION sh "${SAFE_CHAIN_INSTALLER}"; then
			echo "safe-chain: install failed (continuing)" >&2
		fi
		strip_safe_chain_fish_line
	else
		echo "safe-chain: installer checksum verification failed (skipping)" >&2
	fi

	rm -f "${SAFE_CHAIN_INSTALLER}"
	trap - EXIT
fi
