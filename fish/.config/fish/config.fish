# PATH
# -g: ユニバーサル変数（fish_user_paths）に書かない。ユニバーサル変数はこのファイルから
# 行を消しても残り続け、撤去済みのディレクトリが PATH の先頭側に居座る
fish_add_path -g ~/.bun/bin
fish_add_path -g ~/.local/bin

# repo 配置を実体パスから導出（repo をどの場所に置いても self-contained）
# config.fish は symlink 経由で読まれるため realpath で実体に解決してから 4 段上る
set -l dotfiles_root (dirname (dirname (dirname (dirname (realpath (status filename))))))

# mise setting
# repo 内の config をグローバル config として使用。
# 新規マシンの初回のみ ./bootstrap.sh が設定する（ここは対話シェル用）。
# MISE_GLOBAL_CONFIG_ROOT は {{ config_root }} を repo ルートへ解決し、
# dotfiles の template レンダリング（opencode.json の instructions）で使われる。
set -gx MISE_GLOBAL_CONFIG_FILE "$dotfiles_root/mise/config.toml"
set -gx MISE_GLOBAL_CONFIG_ROOT "$dotfiles_root"
if status is-interactive
    mise activate fish | source
    # direnv: ディレクトリごとの環境自動切替（.envrc / devbox 連携）
    direnv hook fish | source
else
    mise activate fish --shims | source
end

# kakoi のシム（ai/kakoi/shim/codex）。対話シェルでは mise/config.toml の
# env._.path が hook-env のたびに shim を tool の bin より前へ置き直すので、
# ここでの prepend は hook-env が走らない非対話シェル（--shims 側）のための保険。
# ここだけに頼ると、hook-env が PATH を組み直した時点で mise 管理の codex 本体に負ける。
fish_add_path -g --prepend --move "$dotfiles_root/ai/kakoi/shim"

# devbox global（php / xdebug / pcov のツールチェーン。nix store ベースでホストを汚さない）
# devbox は $SHELL で出力の構文を決めるので、bash などから起動された fish
# （エージェントの Bash ツール、cron、herdr）では bash 構文が流れてきて
# source が構文エラーになる。shell 指定フラグは無いため $SHELL を fish に固定する
#
# 動かす devbox の版は mise が入れた版に合わせる（理由は mise/config.toml の [env]）。
# [env] の値は hook-env が走るまで届かず、非対話シェルには最後まで届かないので、
# ここでも入れる。無いと devbox が自分で保存した古い版の本体を動かし、
# 起動のたびに devbox.lock を書き戻す
set -l devbox_version (mise current aqua:jetify-com/devbox 2>/dev/null)
test -n "$devbox_version"; and set -gx DEVBOX_USE_VERSION $devbox_version
SHELL=(status fish-path) devbox global shellenv --init-hook | source

# devbox が上の出力で定義する refresh-global は、$SHELL を固定せずに devbox を
# 呼び直すため、同じ理由で構文エラーになる。$SHELL を固定した版で上書きする
function refresh-global --description 'Recompute the devbox global environment'
    SHELL=(status fish-path) devbox global shellenv --preserve-path-stack -r | source
end

# environment
set -gx EDITOR nvim
set -l is_wsl false
if bash "$dotfiles_root/scripts/host.sh" is-wsl
    set is_wsl true
    set -gx BROWSER powershell.exe
end
set -gx PAGER 'less -R'
set -gx BAT_THEME OneHalfDark

# fish greeting 抑止（tide がプロンプトを描くため起動挨拶は不要）
set -g fish_greeting

if status is-interactive
    # alias
    alias cat 'batcat --paging=never'
    alias bat batcat
    alias fd fdfind
    # WSL → Windows クリップボード (UTF-8 → UTF-16LE + BOM 変換で文字化け回避)
    if test "$is_wsl" = true
        alias clip 'iconv -t utf16 | clip.exe'
    end

    # config 再読込（設定変更を即時反映）
    alias reload 'source ~/.config/fish/config.fish'
    # 完全リスタート（環境変数・関数を全部作り直し）
    alias reshell 'exec fish'

    abbr ls 'eza --icons --grid --group-directories-first'
    abbr ll 'eza --icons -m --long --all --git --time-style=long-iso --group-directories-first'
    abbr lt 'eza --icons --tree --level=2'

    # git
    abbr gst 'git status'
    abbr gco 'git checkout'
    abbr gbr 'git branch -vv'
    abbr gl 'git log --oneline --graph --decorate -20'
    abbr gd 'git diff'
    abbr ga 'git add'
    abbr gcm 'git commit -m'
    abbr gp 'git push'
    abbr gpl 'git pull'
    abbr gcb 'git checkout -b'
    abbr gdst 'git diff --stat'
    abbr gpsup 'git push --set-upstream origin HEAD'
    abbr gap 'git add -p'
    abbr gls 'git log --oneline --grep'

    # AI usage ledger（bunx で実行。たまにしか使わないため install はしない）
    abbr ccul 'bunx ccusage-ledger'

    # fzf default (zoxide の _ZO_FZF_OPTS とは独立)
    set -gx FZF_DEFAULT_OPTS "
        --height 40%
	--layout reverse
	--border
	--info inline
	--preview-window right:60%:border-rounded
    "

    # zoxide setting（共通の高さ・レイアウト・枠は FZF_DEFAULT_OPTS が適用済み）
    set -gx _ZO_FZF_OPTS "
        --no-sort
	--preview 'eza --icons --tree --color=always --level=1 {2..}'
    "
    zoxide init fish | source

    # atuin: fish 履歴を atuin DB に置き換え（Ctrl-R で高速履歴検索）
    atuin init fish | source

end

# Safe-chain: 導入済み環境でのみロード（未導入マシンでは無視）
if test -f "$HOME/.safe-chain/scripts/init-fish.fish"
    source "$HOME/.safe-chain/scripts/init-fish.fish"
end
