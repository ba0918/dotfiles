# 外部ツール依存

このリポジトリの設定ファイルが正しく動くために必要な外部ツール。
多くは `mise/config.toml` の `[bootstrap.packages]`（apt パッケージ）と
`[tools]`（バイナリツール）で宣言されており、`mise bootstrap` で一括導入される。

## git

`git/.gitconfig` は以下に依存する:

- **delta** — `core.pager` と `interactive.diffFilter` に使う色付き diff ビューア。
  `[bootstrap.packages]` の `apt:git-delta` で導入。未インストールでも `.gitconfig`
  自体は読み込めるが、`delta: command not found` で怒る。一時回避は
  `git -c core.pager=less diff`
- **gh** — GitHub の credential helper（`!gh auth git-credential`）。
  `[tools]` の `gh` で導入
- **glab** — GitLab の認証は `glab auth login` で SSH 鍵を発行・GitLab へ登録する。
  `[tools]` の `glab` で導入
- **secretlint** — `git init` テンプレートの pre-commit hook が staged ファイルを検査する。
  PATH 上の `secretlint` は使わず、`git/.config/secretlint/` の設定と `package.json` +
  lockfile を `[dotfiles]` が `~/.config/secretlint/` に実体で配り（template モード）、
  そこへ固定した secretlint と preset を `mise run bootstrap` が `npm ci` で入れる。
  hook は config の隣の `node_modules/.bin/secretlint` を直接呼ぶ。symlink で配らないのは、
  kakoi の作業用プロファイルが `~/.config` を隠して読み取り専用で戻すとき、リンクの名前は
  戻らないため（[kakoi](kakoi.md#作業用のプロファイル)）。
  PATH 依存にしないのは、環境ごとに別の secretlint（preset を同梱しない mise の
  `npm:secretlint` 版など）が拾われて hook が壊れたことがあるため。
  実行に `node` が要り、PATH に無ければ mise の shims から探す。
  未導入なら hook は fail-secure で commit を拒否する（`mise run bootstrap` で入る）
- **マシンごとの git identity** — `[user]` は repo に持たない（環境分離）。
  `~/.config/git/config.local`（gitignore 済み）を include して各マシンで設定する:
  ```bash
  git config --file ~/.config/git/config.local user.name "<名前>"
  git config --file ~/.config/git/config.local user.email "<メール>"
  ```
- **環境固有語の一覧** — pre-commit hook は、staged のファイルパスと追加行に
  `${XDG_STATE_HOME:-~/.local/state}/leak-terms.txt` の語（利用者名・ホスト名など）が
  含まれるとコミットを拒否する。1 行 1 語の固定文字列で、大文字小文字は区別しない。
  語そのものを repo に書かないため、一覧は repo に持たず各マシンで作る。
  一覧が無い・空のときも hook は fail-secure でコミットを拒否する
- **プロジェクトの hook への中継** — pre-commit hook は自分の検査が通ったあと、
  repo のルートに `lefthook.yml` か `.lefthook.yml` があれば
  `lefthook run pre-commit --no-auto-install` を、hooks ディレクトリに実行可能な
  `pre-commit.local` があればそれを、この順で呼ぶ。プロジェクトは `lefthook.yml` だけを
  持てばよく、このマシンでは `lefthook install` を打たない（打つと lefthook が
  この hook を `pre-commit.old` に退避して自分の hook に置き換え、検査が止まる）。
  lefthook は `[tools]` の `lefthook` で入り、PATH に無ければ mise の shims から探す。
  見つからなければコミットを拒否する。dotfiles 自身は hk からこのスクリプトを呼ぶ。
  ほかのリポジトリ向けの Git テンプレートは hk には中継しない
- **hk** — dotfiles 自身で試用する Git フックの実行ツール。ルートの `mise.toml` と
  `mise.lock` で版と配布物を固定する。Pkl の評価器は同梱され、別途 Pkl の導入は不要。
  登録・切り戻しは [テストの手順](commands.md#テスト)を参照

## fish

`fish/.config/fish` は以下に依存する:

- **fish 本体** — Ubuntu 24.04 は同梱の PPA、26.04 は標準の universe から `apt:fish` で 4.x を導入。
  `scripts/host.sh ubuntu-suite` が /etc/os-release を確認する
- **シェルツール** — `bat` / `fd-find` / `eza` / `zoxide`。
  config.fish の alias / abbr / プロンプト連携に使う。`bat` と `fd-find` は
  `[bootstrap.packages]` の `apt:*` 宣言、`eza` と `zoxide` は `[tools]` で導入する
- **fzf** — fisher プラグイン `patrickf1/fzf.fish` が PATH 上の `fzf` を呼ぶ。
  apt 版は 0.44 系でプラグインが前提にする新しめのオプションに追いつかないため、
  `[bootstrap.packages]` ではなく `[tools]` の `fzf` で導入する
- **clipboard2path-wsl** — 自作ツール（[ba0918/clipboard2path-wsl]）。
  クリップボードの画像をファイル保存してパスを返す daemon。
  binary は `[tools]` の `github:ba0918/clipboard2path-wsl` で GitHub Releases から
  直接導入する。バイナリと wl-clipboard は共通で、WSL のときだけ初期化する。systemd user service と
  wl-paste wrapper は `clipboard2path-wsl init --no-hook` が生成する
  （fish hook のみ `conf.d/clipboard2path.fish` を dotfiles 管理）
- **Aikido Safe Chain**（[AikidoSec/safe-chain]）— npm / pnpm / bun / pip 等の
  パッケージマネージャをラップし、マルウェア検知 + 最小リリース年齢（デフォルト 48h）
  を適用。実体は `~/.safe-chain/`（dotfiles 管轄外）。`bootstrap.sh` が sha256
  検証付きで導入。config.fish は存在する場合のみ source する。
  起動経路と順序は [kakoi の PATH](kakoi.md#起動経路と-path)、
  検査条件は [Safe Chain の仕様](spec/safe-chain-path.md)を参照。
  隔離（kakoi）の中も同じ PATH を継承するので、codex が起動する
  パッケージマネージャも Safe Chain を通る（隔離の中で `npm safe-chain-verify` と実際の
  `npm install` が通ることは実測済み）。`~/.safe-chain` は隔離の中では読み取り専用で、
  マルウェア DB の更新はホスト側の実行に任せる（隔離の中で更新が要る状態になったときの
  振る舞いは未検証）。Claude Code が起動する MCP サーバーも同じ `env.PATH` で起動すると
  考えられる（未検証）。今は `npx` / `uvx` で起動する MCP サーバーが無い（context7 は
  HTTP）ので影響は無く、browser-use プラグインを有効にすると `uvx` 起動なので Safe Chain
  の shim を通る

## nvim

- **neovim** — `[tools]` の `neovim`。LazyVim は Neovim 0.12+ を要求。
  旧 appimage（`/opt/nvim`）は廃止済み

## yazi

- **yazi** — `[tools]` の `yazi`。`ya` 関数で起動すると終了時のカレント
  ディレクトリに移動。`S` で ripgrep によるファイル内容検索、`E` で
  現在のディレクトリを開く。WSL は Explorer、ネイティブの GUI は xdg-open を使う

## glow

- **glow** — `[tools]` の `glow`（`aqua:charmbracelet/glow`）

## herdr

- **herdr** — `[tools]` の `herdr`（`aqua:herdrdev/herdr`）
- **herdr-file-viewer** — プラグイン。`herdr plugin install smarzban/herdr-file-viewer`
  で手動導入。`plugins.json` は生成物のため repo 除外

## devbox / PHP

PHP ツールチェーン（php / xdebug / pcov / composer）は mise ではなく
devbox（nix ベース）で管理する。aqua に php 拡張の管理が無く、mise では
ext の再ビルドが手動になるのが理由。

- **devbox** — `[tools]` の `aqua:jetify-com/devbox` で導入。devbox は
  `~/.cache/devbox/current-version` に書かれた版の本体を自分でダウンロードして動かすので、
  何も指定しないと mise が入れた版は使われない。`DEVBOX_USE_VERSION` に mise の版を入れて、
  入れた本体がそのまま動くようにしている（`mise/config.toml` の `[env]` と fish の config.fish）。
  `devbox version update` は使わない（mise の検証と `minimum_release_age` を通らない版が入る）
- **nix** — devbox が初回実行時に single-user モードで自動導入する（daemon 不要）。
  fish の config.fish が `devbox global shellenv --init-hook` を source して PATH を通す
- **direnv** — `[tools]` の `direnv` で導入。プロジェクト単位の環境自動切替に使う。
  `devbox generate direnv` で `.envrc` を生成すると cd した瞬間に devbox 環境が有効になる
- **timecop flake** — `devbox/flake/` が実体。nixpkgs に php-timecop が無いため
  自前の flake でビルドする。レガシープロジェクト専用（グローバルには入れない）

## LLM ツール（claude / codex / opencode）

- **claude-code** — `[tools]` の `claude`（`aqua:anthropics/claude-code`）で導入。
  最新追従を優先し `minimum_release_age` を per-tool で 0d にしている。
  設定は `ai/claude/` で管理
- **codex** — `[tools]` の `codex`（`aqua:openai/codex`）で導入。同じく per-tool で 0d。
  設定は `ai/codex/` で管理
- **opencode** — `[tools]` の `npm:@opencode/cli`（v2）で導入。同じく per-tool で 0d。
  v2 は GitHub Release に無く aqua から取れないため npm パッケージを使う。aqua を通らないので
  cosign / Attestations の検証は無い。
  パッケージの bin は postinstall がプラットフォーム別パッケージから実体を置く仕組みで、
  mise が使う aube は既定で lifecycle script を実行しないため、`allow_builds` で
  このパッケージだけ許可している。パッケージは `opencode` と `opencode2` の両方の bin を持つが、
  呼び出しは `opencode` に揃える。
  グローバル config は `ai/opencode/opencode.json` を `~/.config/opencode/` に template 配布し、
  `scripts/generate-deny.sh opencode-apply` が deny を注入する。
  バックグラウンドのサービスが設定を保持するので、適用後は `opencode reload` で読み直させる。
  v1（`aqua:anomalyco/opencode`、`~/.opencode/` を読む）は 2026-10-04 に外した。
  **claude-skills** プラグインは `opencode plugin ba0918/claude-skills --force --global`
  で導入していた（v1 時代の手順。v2 での導入方法は未確認）

`ai/shared/` の共通契約（`interaction.md` / `human-readable.md` / `tools-guide.md` / `review-seats.md`）は
`~/.claude/rules/` にシンボリックリンクして常時適用する。Claude 専用の
agent 定義（`judge.md` / `scout.md`）は `ai/claude/agents/` から同様に symlink する。output-style の `persona/gal.md` は
`~/.claude/output-styles/` から symlink する。これにより `@` 参照を使わずに
すべてのモデルで共通設定が効く

Codex と DSH は rules ディレクトリを持たないため、グローバル指示ファイルから
共有契約を絶対パスで参照する。`~/.codex/AGENTS.md` と `~/.dsh/AGENTS.md` は
どちらも template 配布で、`ai/shared/` の実体を指す。DSH は
`$DSH_HOME/AGENTS.md`（既定 `~/.dsh/AGENTS.md`）に加えて `~/.agents/AGENTS.md` も
ユーザーグローバル指示として読み、内容が同一なら重複排除される

hook スクリプトの実体は `ai/shared/hooks/` にあり、Claude Code と Codex
の両方に同じファイルを配布する。`detect_*.py` は同じディレクトリの
`hook_input.py` を import するため、配布先ごとに `hook_input.py` も併せて配る。
以前は Claude 用と Codex 用に同じ検出ロジックを 2 部持っていたが、
イベント形式の差は `hook_input.edited_files` が吸収するので統合した。

### command-guardian

Bash の PreToolUse hook は、削除などの破壊的な操作を対象パスで判定する
`command-guardian hook` を Claude Code（`--agent claude`）と Codex（`--agent codex`）から呼ぶ。
バイナリは `[tools]` の `github:ba0918/command-guardian` で導入し、hook からは
PATH 上の mise shim で起動する。この repo が導入するものなので `run-if-present` では包まない。

利用者設定の正本は `ai/command-guardian/config.toml` で、`[dotfiles]` が
`~/.config/command-guardian/config.toml` に template で実体を書き出す。
ホストが人の目を通さず従う設定なので、symlink にすると dotfiles を作業場所にした
隔離の中から緩められる。直したら `mise bootstrap dotfiles apply` で配り直す。

配布する設定は `unknown.verdict = "block"` にしている。分類できない対象は既定では `ask` だが、
command-guardian の Codex モードは `ask` を何も返さず Codex の承認フローに委ねる。
Codex は kakoi のシムから承認を外して起動するので、`ask` のままだと確認なしで通る。
その代わり Claude Code でも分類できない対象は確認ではなく拒否になる。

`[[commands.guard]]` には、kakoi プロファイルの git / gh の見張りと、未コミットの作業を
消す git 操作（`reset --hard`、`clean -f`、`stash drop` / `clear`、`branch -D`）を書いている。
kakoi で包むのは Codex だけなので、ホストで動く Claude Code にはこちらで同じ柵を置く。
判定は、kakoi が Codex 側で止めている操作と戻せる操作を `ask`（Claude Code では確認して
続けられる）、それ以外で失うと戻せない操作と hook の迂回を `block` にしている。

判定規則・設定キー・プロジェクト設定（`.command-guardian.toml`）の扱いは
command-guardian の README を参照。

OpenCodeは `ai/opencode/opencode.json` をtemplateで配り、Bashと同梱プラグインを登録する。
プラグインはmiseの `github-ba0918-command-guardian/latest/opencode` ディレクトリを参照する。
`MISE_DATA_DIR` を優先し、未指定ならXDGのdataディレクトリ配下のmiseを使う。
`mise upgrade github:ba0918/command-guardian` で本体と同梱プラグインが一緒に更新されるため、
別途 `plugin add` やGitタグの差し替えは不要である。更新後のサーバー再起動で反映する。

通常のOpenCodeバックグラウンドサービスへの接続と認証はguardian側で自動取得する。
この機能は0.1.2には含まれず、command-guardianの次回リリースが必要である。
明示起動したサーバーやremote接続では、guardianの導入ガイドに従って接続オプションを設定する。
認証情報はdotfilesへ保存しない。

### kakoi

`github:ba0918/kakoi` と `apt:bubblewrap` を mise で導入する。
この repo が管理するのは `ai/kakoi/` の起動シム・プロファイル・代替コマンド。
配布方法、PATH、トークン、隔離の限界は [kakoi の運用](kakoi.md)を参照。

### hook の repo 外依存

`~/.claude` / `~/.codex` の hook 設定には、この repo が導入しない対象を
参照するものがある。新マシンではこれらは存在しないので、すべて
`run-if-present` の `path` mode 経由で起動し、対象が無ければ無音でスキップする。
hook が動く PATH で `run-if-present` が解決できる必要があるが、そこに載る経路は
Claude 側と Codex 側で違う。

起動経路ごとの設定は [kakoi の PATH](kakoi.md#起動経路と-path)を参照。
Claude Code は生成済み settings.json、Codex は起動元から継承した PATH を使う。

`run-if-present` は `mise/config.toml` の `[tools]` table
（`github:ba0918/run-if-present`）で導入する。

| 参照先 | 使う設定 | 管轄 |
|--------|----------|------|
| `$HOME/develop/claude-notify` | `30-hooks.json` の Notification / Stop | 別 repo。手動 clone |
| `~/.claude/hooks/herdr-agent-state.sh`、`~/.codex/herdr-agent-state.sh` | 両者の SessionStart | herdr 管轄。dotfiles 配布外 |

`run-if-present` の呼び出し方:

```bash
run-if-present path <存在チェックするパス> -- <実行するコマンド>
run-if-present --chdir <作業ディレクトリ> path <パス> -- <コマンド>
```

Orca（エージェント向け IDE）の hook はこの repo で管理しない。Orca は自分の hook を
`~/.claude/settings.json` と `~/.codex/hooks.json` へ自分で書き込み、自分が書く文字列と
完全に一致しない記述は自分のものと認めずに挿入し直す。repo 側に写しを持っても
Orca の版が変わるたびにずれるので、書き込みは Orca に任せる。そのため
`mise bootstrap` の直後は Orca の hook が消えており、Orca が次に書き込むまで戻らない。
`mise bootstrap dotfiles status` が `~/.codex/hooks.json` を「差分あり」と出すのも
Orca の追記によるもので、異常ではない。

agentic-connector のメイン間通信の hook も、この repo に写しを持たない。
`agentic-connector messaging enable codex` が `~/.codex/hooks.json` の SessionStart、
UserPromptSubmit、SessionEnd に hook を 1 つずつ足し、`~/.codex/config.toml` に
`[mcp_servers.agentic-message]` を書く。Orca と違い、`mise bootstrap` が hooks.json を
描画し直した直後に `ai/agentic-connector/apply-seats` が入れ直すので、消えたままには
ならない。同じ内容で書き直されるため、Codex の `/hooks` での信頼も残る。
`mise bootstrap dotfiles status` が「差分あり」と出す点は Orca と同じ。
この hook は `node` が `PATH` に無いとき、または連携スクリプトが読めないときは何もせず
正常終了する（`codex-review` プロファイルの席がこれに当たる）。

`statusLine` は `[tools]` の `github:ba0918/claude-statusline` で入れる `claude-statusline` を
`run-if-present command claude-statusline` で起動する。この repo が導入するものだが、
`mise install` をまだ流していないマシンでは statusline のたびに「コマンドが無い」エラーが
出続けるので、`command` mode で包んで何も出さないようにしている。`claude-statusline` は
引数を受け付けない（渡すと終了コード 2）。

`run-if-present` が飲み込むのは「依存が無い」ケースだけで、コマンド自体の失敗は
そのまま終了コードとして伝播する。存在チェック自体が失敗した場合（権限エラーなど）、
旧ラッパーは無音だったが、`run-if-present` は 1 行の診断を出して終了コード 1 で終了する。

## その他

- **apm** — `[tools]` の `pipx:apm-cli` で導入。Agent Package Manager。
  ユーザースコープの `~/.apm/apm.yml` は `ai/apm/apm.yml` から実体配布し（apm が書き戻すと
  symlink が実ファイルに置き換わるため）、
  `mise run bootstrap` の `scripts/apm-sync.sh` が宣言どおりに規範スキルを
  `~/.claude/skills` と `~/.agents/skills` に入れる。自分のリポジトリ
  （規範の `ba0918/agentic-rules`、workflow の `ba0918/agentic-workflow` 等）は pin せず
  main を追従する。他者のリポジトリは `#<commit>` で pin し、上流の変更が bootstrap で
  勝手に入らないようにする。スキルはエージェントが人の目を通さず従う指示文なので、
  pin を動かすときは上流の差分を読んでから `ai/apm/apm.yml` の hash を書き換える。
  名前を渡さない `apm update -g` は pin を上流の新しいリリースタグへ書き換えるので、
  `apm-sync.sh` は pin の無い項目だけを `apm update` に渡し、残りを `apm install -g`
  （`apm.lock.yaml` と pin の commit に留まる）で入れる。
  そのマシンで開発中のスキルは、`~/.claude/skills/<名前>` と `~/.agents/skills/<名前>` を
  開発 repo のスキルディレクトリへの symlink にし、apm.yml の項目をマシン固有の
  `~/.config/dotfiles/apm-dev-skills` に 1 行ずつ書く。`apm-sync.sh` はその項目を外した
  manifest で apm を実行し、終わったら `~/.apm/apm.yml` を元に戻す。apm は symlink を
  経由した配置を拒否するので、一覧に無いまま symlink にすると install 全体が失敗する。
  既に apm で配った項目を移すときは、編集済みのファイルを退避してから
  `apm uninstall -g <項目>` で lock から外し、その後で symlink を張る
  プロジェクト単位の `apm.yml` はそれぞれのリポジトリで管理する
- **kemi** — 変更を人のレビューに出すローカルの diff ビューア。本体は `[tools]` の
  `github:ba0918/kemi`（自分がリリースするので `minimum_release_age` は per-tool で 0d）、
  エージェント向けの使い方は apm の `ba0918/kemi/skills/kemi` で配る。
  `ai/claude/CLAUDE.md` と `ai/codex/AGENTS.md` が、diff-review の提示手段としてこのスキルを指定する
- **kemi / shoryo を別マシンのブラウザから開く** — どちらも既定では `127.0.0.1` で
  待ち受けるので、サーバーで起動した画面を別マシンのブラウザから開くには、待ち受け
  アドレスなどを環境変数で渡す（kemi 0.6.0 / shoryo 0.9.0 以降）。値（ホスト名、アドレス、
  ポートの範囲）はマシン固有なので repo に持たず、各マシンの `~/.config/fish/conf.d/` に
  未追跡のファイルを置く。fish は `conf.d/*.fish` を起動時に読み込み、`symlink-each` 配布は
  未追跡のファイルに触れないので、読み込むための仕組みは repo に無い。ファイルを置かない
  マシンでは既定のまま動く:
  ```fish
  # ~/.config/fish/conf.d/local.fish（例。値は各マシンのものに置き換える）
  set -gx KEMI_BIND 192.0.2.10        # 待ち受けアドレス（IPv4）
  set -gx KEMI_PUBLIC_HOST myhost     # 表示する URL のホスト名
  set -gx KEMI_PORT_RANGE 8000-8009   # 空いている最小の番号を使う
  set -gx KEMI_NO_OPEN 1              # ブラウザを自動で開かない
  set -gx SHORYO_BIND 192.0.2.10
  set -gx SHORYO_PUBLIC_HOST myhost
  set -gx SHORYO_PORT_RANGE 8000-8009
  ```
  kemi と shoryo は同じポートの範囲を共有できる。引数を渡せば引数が優先され、値が不正な
  ときは URL を出す前にエラーで終了する。`127.0.0.1` 以外で待ち受けると、diff や質問の画面が
  認証なしの平文 HTTP でそのネットワークに公開されるので、`0.0.0.0` ではなく、信頼できる
  ネットワーク（tailnet など）のアドレスを指定する。値は fish を起動し直したセッションから効く
- **python** — `[tools]` の `python`（3.15 系）。PATH 上の `python` / `python3` の版を決める。
  宣言が無いと mise のシムは `python3` を system の 3.12 へ落とし、system に無い `python` は
  エラーになる。しばらく 3.14 系に留めていたのは、apm が固定していた pyyaml 6.0.3 に
  3.15 用の配布物が無く、apm の依存の解決結果を lock に記録できなかったため。pyyaml 6.0.4
  が 3.15 用の wheel を同梱するようになったので 3.15 系へ移した。hook は `/usr/bin/python3`
  を絶対パスで呼ぶので、system の 3.12 のまま動く
- **ripgrep** — `[tools]` の `ripgrep`。旧 apt 版から mise 管理へ移行済み
- **ollama** — `[tools]` の `ollama`（aqua）。公式 installer は使わず
  `ollama serve` で手動起動
- **tea** — `[tools]` の `go:gitea.dev/tea`。Gitea / Forgejo の CLI
- **ブラウザ自動化の依存** — agent-browser と Playwright が使う Chromium の
  共有ライブラリと CJK / 絵文字フォントを `[bootstrap.packages]` で宣言

## サプライチェーン対策

3 層構成でパッケージの導入リスクを軽減する:

1. **mise `minimum_release_age = "24h"`** — ツールバイナリの導入をリリースから
   24 時間以上経過したものに制限。ツール単位で待たない（0d）例外がある。
   例外の対象と理由は [mise/config.toml](../mise/config.toml) の `[tools]` を参照。
   aqua と github backend では検証方式が異なるため、同じ 0d でも導入元を確認する。
2. **npm / pnpm / bun のネイティブ設定** — 依存パッケージのリリース年齢を 24 時間（1 日）以上に制限
3. **Aikido Safe Chain** — パッケージマネージャをラップし、マルウェア検知 +
   最小リリース年齢を適用。`bootstrap.sh` が sha256 検証付きで導入

### ツールの版の記録（mise.lock）

`[tools]` はほとんどを `latest` で宣言している。実際に入れた版は `mise/mise.lock` に
記録する（npm のツールは依存の解決結果を `mise/.mise/locks/` にも持つ）。aqua と github の
ツールは取得元とチェックサムも記録される。cargo と go のツールは版だけになる。

- `mise up` / `mise install` が lock を書き換える。上がった版は `git diff mise/mise.lock` で
  見える。差分はまとめてコミットしてよい
- 新しいマシンの `mise install` は、その時点の最新ではなく lock の版を入れる。最新に
  上げるのは `mise up`
- lock が無いマシンでは自動では作られない。`mise lock --global` で作る
- 記録するのは linux-x64 だけ（`lockfile_platforms`）。別の OS や CPU のマシンを足すときは
  ここに足して `mise lock --global` をやり直す
- やめるときは `lockfile` の 2 行と `mise/mise.lock`、`mise/.mise/` を消す

2 の設定ファイル（`npm/.npmrc`、`bun/.bunfig.toml`、`pnpm/.config/pnpm/config.yaml`）は
`[dotfiles]` のリンクでホームから参照される。dotfiles を作業場所にした kakoi の中から
書き換えられないよう、kakoi の default プロファイルがこの 3 つのディレクトリを読み取り専用にする。

### npm に publish するとき

`npm login` は使わない。`~/.npmrc` は `npm/.npmrc` へのリンクなので、login が書く
トークンが repo の作業ツリーに残り、kakoi の中からも読める。`npm/.npmrc` は
`//registry.npmjs.org/:_authToken=${NPM_TOKEN?}` でトークンを環境変数から参照するだけにし
（`?` を付けると未設定のとき空になり、`${NPM_TOKEN}` という文字列を送らない）、
トークンは npmjs.com で作った publish 用の granular access token を
`~/.config/npm/publish-token`（`chmod 600`）に置く。publish は fish の `npm-publish` で行い、
このファイルの中身をその 1 回の `npm publish` にだけ `NPM_TOKEN` として渡す。
`~/.config/npm` は kakoi の default プロファイルが隠し、`NPM_TOKEN` も `*_TOKEN` として消える。

この 3 層は mise が適用する側の対策で、mise 本体は対象外。mise 自身は導入時に
[mise/install.sh](../mise/install.sh) が GPG 署名を、更新時は self-update の zipsign
署名を検証する。ただし冷却期間は無く、リリース当日の版へ上がりうる。

## Docker Engine（ネイティブ Ubuntu / WSL）

`docker/install.sh` が Docker 公式 apt リポジトリ・`docker-ce` 一式・
`/etc/docker/daemon.json`・`docker` グループを整える。新規の apt ソースには
ホストの Ubuntu コード名を使う。WSL だけ `/etc/wsl.conf` の `systemd=true` を設定する。

`[bootstrap.packages]` には入れない。会社 PC のように Docker Desktop の
WSL 統合が daemon を提供する環境で `docker-ce` を入れると
`/var/run/docker.sock` を取り合うため、Desktop を検出したら何もせず終了する。

`daemon.json` の `bip`（bridge IP）はデフォルトの 172.17.0.0/16 が社内 LAN と
重なったため、192.168.100.0/24 に固定している。値を変えるときは社内 LAN と
VPN の経路表と重ならないことを先に確認する。

## sshd（Windows ホストから WSL へ接続）

`ssh/install.sh` が sshd の hardening drop-in・`openssh-server`・ssh.socket の
待受アドレス drop-in・`~/.ssh/authorized_keys`・`/etc/wsl.conf` の `systemd=true`
を冪等に整える。Windows 側の公開鍵は、`cmd.exe` に `%USERPROFILE%` を尋ねて
`%USERPROFILE%\.ssh\id_ed25519.pub` を探す（追加のパッケージは要らない）。

`openssh-server` を `[bootstrap.packages]` に入れないのは、apt がインストール直後に
リスナーを起動するため、hardening が先に置かれていないと初回起動がパスワード認証
有効のまま外に出るから。スクリプトは drop-in を置いてからパッケージを入れる。

Ubuntu の sshd は socket activation（`ssh.socket`）で起動するため、`sshd_config` の
`Port` / `ListenAddress` は効かず、待受アドレスは `ssh.socket.d/` の drop-in で持つ。
WSL の mirrored networking では 0.0.0.0 待受が Windows ホスト経由で LAN からも
届くので、loopback（127.0.0.1 / ::1）だけに絞っている。LAN から使いたくなったら
`ssh/ssh.socket.d/10-dotfiles.conf` の `ListenStream` を広げる。

[AikidoSec/safe-chain]: https://github.com/AikidoSec/safe-chain
[ba0918/clipboard2path-wsl]: https://github.com/ba0918/clipboard2path-wsl
