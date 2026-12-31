# コマンドリファレンス

## セットアップ

```bash
# 新マシンでの一括適用（config 場所解決 + trust + apt 設定込み）
./bootstrap.sh

# mise で一括適用（2 回目以降 / fish 経由）
mise bootstrap
mise bootstrap --dry-run            # 何が起きるか確認
mise bootstrap --skip packages      # 一部スキップ
```

## dotfiles の管理

```bash
mise bootstrap dotfiles diff        # 配布時に変わる内容を確認
mise bootstrap plan                 # 宣言したリソースの変更予定（hook・task 全体は dry-run で確認）
mise bootstrap dotfiles status      # 適用状態（applied/missing/differs）
mise bootstrap dotfiles status --missing
mise bootstrap packages status --missing
mise bootstrap dotfiles apply --dry-run
mise bootstrap dotfiles unapply --dry-run
```

## 認証

```bash
gh auth setup-git                   # GitHub の credential helper に gh を登録
glab auth login                     # GitLab のブラウザ認証 + SSH 鍵発行・登録
```

## LLM 設定の管理

settings.json は `ai/claude/conf.d/` で分割管理し、`build-settings` で合成する。
パイプラインの詳細は [meta/LLM-SETTINGS.md](../meta/LLM-SETTINGS.md) を参照。

```bash
ai/claude/build-settings            # conf.d/ を合成して ~/.claude/settings.json に書き込み
ai/claude/build-settings --dry-run  # 書き込まず stdout に出力
ai/claude/build-settings --clean    # runtime allow をリセットしてベースラインに戻す
ai/claude/build-settings --status   # managed vs runtime allow の内訳を表示（書き込まない）
scripts/generate-deny.sh claude     # deny-patterns.yaml → Claude Code 形式で stdout
scripts/generate-deny.sh opencode   # deny-patterns.yaml → OpenCode 形式で stdout
scripts/generate-deny.sh opencode-apply  # ~/.config/opencode/opencode.json の deny を上書き
bash scripts/apm-sync.sh            # 規範スキルを同期（bootstrap でも実行）。pin の無い項目は最新へ、pin した項目は据え置き
```

### Antigravity CLI のステータスライン

起動中の `agy` を閉じてから、次のコマンドを実行する。

```bash
mise install github:ba0918/claude-statusline  # agy 対応は v0.2.0 以降
mise run agy:statusline -- --dry-run          # 変更予定だけ確認
mise run agy:statusline                       # 有効化。次回の agy 起動から反映
```

`agy` 自身が設定を書き戻すため、bootstrap では設定全体を配布しない。このタスクは
`~/.gemini/antigravity-cli/settings.json` の `statusLine` だけを変更し、初期設定では組み込み表示の下に
カスタム表示を追加する。別のカスタムコマンドが設定されていれば上書きしない。切り替える場合は
先に agy の `/statusline delete` で解除する。同じ操作で組み込み表示だけに戻せる。

## テスト

GitHub Actions（`.github/workflows/ci.yml`）が main への push で全テスト・shellcheck・
secret スキャン（gitleaks + secretlint）を回す。PR 運用ではないので CI は入った後の
検知器であり、push 前に手元で回すのが基本。

このリポジトリだけで hk を試用する。コミット前に ShellCheck と Git テンプレートの
pre-commit hook（環境固有語と secretlint の検査）、push 前に全テストが走る。
コミット前は未ステージの変更を一時退避し、ステージ済みの内容を検査してから元に戻す。
自動修正や自動ステージはしない。環境固有語の一覧が無いとコミットを拒否する
（[依存](dependencies.md)の「環境固有語の一覧」）。
secretlint の依存は `mise run bootstrap` が `~/.config/secretlint` に入れる（単独では
`npm ci --prefix ~/.config/secretlint --ignore-scripts --no-fund --no-audit`）。
ShellCheck の版は CI・hk とも `mise/config.toml` を参照する。更新時は CI の配布アーカイブの
SHA-256 も合わせて更新する。

clone 後、リポジトリのルートで次を実行する。既存の `pre-commit`・`pre-push` があれば、
内容を確認して `git rev-parse --git-path hooks` が示すディレクトリの外へ退避してから
hk を登録する。`--global` は使わない。

```bash
mise trust ./mise.toml
mise install --locked hk
mise x hk -- hk validate
mise x hk -- hk install --mise
```

切り戻す場合は、設定を戻す前に `mise x hk -- hk uninstall` を実行し、移行前の
リポジトリ設定と退避したフックを戻す。Lefthook のグローバル設定は変更しない。

```bash
mise x hk -- hk run pre-commit --plan      # 実行対象を表示（検査・退避はしない）
mise run test                              # 全テスト（scripts/run-tests.sh。CI と同じ入口）
mise run lint                              # 追跡中の bash スクリプト全部に shellcheck（scripts/lint.sh）
```

編集中のシェルスクリプトだけを手元で検査・修正する場合:

```bash
mise x hk -- hk check                      # 変更されたシェルスクリプトを検査するだけ
mise x hk -- hk fix --step shellcheck      # 自動修正できる指摘だけを作業ツリーに反映
git diff                                   # 修正内容を見て、必要な変更を自分でステージする
```

手動実行はステージ済みの内容に限らず、作業ツリー上のファイルを対象にする。
修正後に再検査し、自動修正できない指摘が残っていれば失敗として報告する。
コミット前と CI の全体検査は変わらない。

個別に回すとき:

```bash
pytest ai/shared/hooks/tests               # security hooks（[tools] の pipx:pytest。python3 -m pytest は不可）
bash scripts/test_generate_deny.sh         # deny 生成スクリプト
bash scripts/test_mise_install.sh          # mise 導入スクリプト（署名検証）
bash scripts/test_host.sh                  # WSL 判定と Yazi の起動先
bash scripts/test_docker_install.sh        # Docker 導入スクリプト
bash scripts/test_ssh_install.sh           # sshd 導入スクリプト
bash scripts/test_run_tests.sh             # テスト入口（run-tests.sh）自身
bash scripts/test_lint.sh                  # lint 入口（lint.sh）自身
bash scripts/test_dsh_fork.sh              # dsh の起動 wrapper（dsh-fork.sh）。force-push への追従とビルドの判定
bash scripts/test_agentic_seats.sh         # agentic-connector の席の登録（apply-seats）と seats.json の構成
bash scripts/test_commit_identity.sh       # コミットの作者アドレスの検査（check-commit-identity.sh）
bash scripts/test_pre_commit.sh            # git template の pre-commit hook（環境固有語・secretlint・プロジェクトの hook への中継。要 mise run bootstrap）
```

## agentic-connector の席

`ai/agentic-connector/seats.json` は外部エージェントの席を定義する。どの席にも、隔離の違う
3 つの起動プロファイルがある。委譲するときにプロファイル名で選ぶ。

| プロファイル | 用途 | 作業場所 | ネットワーク | kakoi のプロファイル |
|---|---|---|---|---|
| `review` | 変更のレビュー | 読み取り専用 | モデルの提供元だけ | `*-review`、`external-review` |
| `investigate` | 調査の委譲 | 読み取り専用（ビルド出力の `target/` は書ける） | 制限なし | `*-work` と `readonly-workspace.toml` |
| `implement` | 実装の委譲 | 書ける | 制限なし | `*-work` |

- `investigate` と `implement` は、Web で最新の情報を調べたり依存を入れたりできるよう、
  所有者の判断でネットワークを制限しない。そのため、中から読めるものは外へ送れる。
  隠す範囲と残る露出は [kakoi の作業用プロファイル](kakoi.md#作業用のプロファイル)を参照
- どちらにも GitHub のトークンは入らない。push と GitHub の操作は委譲した側のセッションが行う
- `implement` では中でコミットできる（git worktree の中でも）。pre-commit hook は中でも走る
- DSH の席の `investigate` と `implement` は `--patch ~/.dsh/acp-patches/work.yml` を重ね、DSH 自前の
  シェルのサンドボックスを外す（kakoi が境界。理由は同じ節）。`review` は DSH のサンドボックスを残す
- Codex の席は Codex の ACP アダプタ（codex-acp）を node で直接起動する。どのプロファイルでも
  `CODEX_PATH` で mise 管理の codex を使わせる。`INITIAL_AGENT_MODE` は `investigate` と `implement` が
  `agent-full-access`（kakoi が境界。理由は同じ節）、`review` は `read-only`
- `investigate` と `implement` は `--nested=isolate` で起動する。既定の `exec` では、隔離の中
  （kakoi で隔離した codex など）から呼んだとき外側の隔離のまま動き、作業用プロファイルも
  読み取り専用の設定も効かない
- 実行時間の上限は `review` が無応答 300 秒（agy-neon は 900 秒）・合計 1800 秒、`investigate` が
  無応答 900 秒・合計 3600 秒、`implement` が無応答 900 秒・合計 7200 秒

`mise bootstrap` の post-dotfiles と post-tools の hook が `ai/agentic-connector/apply-seats` を実行する。
Claude Code に MCP 接続（`agentic-connector setup claude user`）を足してから、`seats.json` の席を
`agentic-connector register --file - --update` で user 範囲に登録する。新しい PC では dotfiles の時点で agentic-connector が
まだ入っていないので、post-tools の回で登録される。単独でも実行できる。

```bash
bash ai/agentic-connector/apply-seats   # 席ごとに added / updated / unchanged を表示
```

- 席を変えるときは `seats.json` を編集する。セッションから `register` で同名の席を変えても、次の apply で戻る
- `seats.json` の `@HOME@` は `$HOME`、`@DOTFILES@` はこのリポジトリのルートに置き換わる
- MCP 接続には mise の shim（`~/.local/share/mise/shims/agentic-connector`）を `--command` で記録する。
  版入りの install パスを記録すると、agentic-connector を上げたときに接続が切れる
- 最後に `agentic-connector messaging enable` を claude、opencode、dsh、agy、codex に実行する。
  設定を描画し直すとメイン間通信の連携が消えるので、apply のたびに入れ直す
  - Codex は、有効化の後に `/hooks` で連携の hook を一度信頼するまで参加しない
  - kakoi の内側の Codex は中継を起動できない（`~/.local/state/agentic-connector` に書けない）。
    ほかの製品の会話が中継を動かしている間だけ参加する。参加するのはターミナルの対話セッション
    だけで、`codex exec` と委譲された Codex は参加しない
  - agentic-connector を上げた直後は、以前の版の中継が動いている間 `relay_outdated` になる。
    メイン間通信を使っている会話を全部閉じてから開き直す
- 席が動くには、ほかに次が要る（apply では入らない）
  - Claude Code 以外をメインにするときの MCP 接続: `agentic-connector setup opencode user` など。
    Claude Code の接続が既にあって内容が違うときは warning を出して変えないので、`--update` を付けて手で実行する
  - DSH の席: `~/.dsh/profiles/web/cordis.patch.yml`（`--patch` で渡す。dsh web の設定として作られ、
    モデルの一覧を持つ）
  - DSH の席: `ghq get shiguredo/deepseek-harness` と `dsh --check`（取得とビルド）
  - 各 CLI のログイン: claude、codex、agy、dsh、opencode

## clipboard2path-wsl（WSL 専用）

クリップボードの画像をファイル保存してパスを返す daemon（自作ツール）。
binary は mise の `[tools]` で導入し、systemd unit は `init` で生成する。

```bash
mise install github:ba0918/clipboard2path-wsl
mise x github:ba0918/clipboard2path-wsl -- clipboard2path-wsl init --no-hook  # unit / wl-paste wrapper を再生成
clipboard2path-wsl status           # service / hook / wrapper の状態
systemctl --user restart clipboard2path  # 稼働中のプロセスも新しい導入先へ切り替える
```

aqua 版から移行する既存マシンでも、上の `init --no-hook` を実行する。
サービスの `ExecStart` は導入先を参照するため、設定宣言の変更だけでは切り替わらない。
`./bootstrap.sh` は導入後にこの初期化を行うが、`mise bootstrap` 単独では行わない。
再生成後は `systemctl --user cat clipboard2path` で `ExecStart` が github 版の導入先を
指すことと、`clipboard2path-wsl status` でサービスの状態を確認する。

## DeepSeek Harness（時雨堂 fork）

npm には無いので、ghq の checkout（`shiguredo/deepseek-harness`）をビルドして使う。
fish の `dsh` が `scripts/dsh-fork.sh` を呼ぶ。

```bash
ghq get shiguredo/deepseek-harness  # 初回だけ
dsh --check                # 更新を確認 → 必要なら pnpm install / build → dsh web を起動
dsh                        # ビルド済みのまま dsh web を起動
dsh --check web --no-open  # 引数があればそのまま dsh に渡す（web は省略できない）
```

- dsh はカレントディレクトリで起動する（作業ディレクトリは `process.cwd()` で決まる）
- fork のブランチは upstream への追従のたびに force-push される。`--check` は、手元の
  ブランチが前回取得した remote のコミットのままなら新しいコミットへ移し、未コミットの
  変更や手元のコミットがあれば止まる
- fork の Node 要件がグローバルの node より新しいときは、checkout 直下の
  `.mise.local.toml` で node を指定する（グローバルの gitignore で除外済み）
- グローバル指示は `~/.dsh/AGENTS.md`（`ai/dsh/AGENTS.md` の template）として読まれる

## devbox / PHP

PHP ツールチェーン（php / xdebug / pcov / composer）は mise ではなく devbox
（nix ベース）で管理する。グローバル宣言は `devbox/global/`、
レガシープロジェクト用の timecop 付き php は `devbox/flake/`。

```bash
devbox global list                            # グローバル導入パッケージの一覧
devbox global add <pkg>                       # 追加（devbox.json を更新）
devbox global shellenv --init-hook -r | source  # 環境を再生成して source する
devbox run -- php -v                          # プロジェクト環境でコマンド実行
devbox services start|stop php-fpm            # php-fpm サービス（ポート 8082）
```

レガシープロジェクトで timecop を使う場合:

```bash
devbox init
# devbox.json の packages に追加（<dotfiles> は clone 先の絶対パス）:
#   "path:<dotfiles>/devbox/flake"
#   "path:<dotfiles>/devbox/flake#composer"
devbox generate direnv                        # .envrc を生成
direnv allow                                  # cd した瞬間に timecop 付き php が有効
```

## herdr

config.toml のみ dotfiles 管理。プラグインは手動導入。

```bash
herdr plugin install smarzban/herdr-file-viewer
herdr plugin list
```

## Docker Engine（ネイティブ Ubuntu / WSL）

Docker Desktop 環境では使わない。opt-in の導入スクリプト。

```bash
~/develop/dotfiles/docker/install.sh --dry-run   # 計画を確認
~/develop/dotfiles/docker/install.sh             # 適用（sudo）
```

## sshd（Windows ホストから WSL へ接続）

Windows 側の IDE / エージェントから WSL を ssh で操作するための opt-in スクリプト。
鍵認証のみ・loopback のみ待受にした sshd を systemd で常時起動にする。
先に Windows 側で鍵ペアを作っておく（`ssh-keygen -t ed25519`）と、その公開鍵を
`~/.ssh/authorized_keys` に登録するところまで行う。

```bash
~/develop/dotfiles/ssh/install.sh --dry-run   # 計画を確認
~/develop/dotfiles/ssh/install.sh             # 適用（sudo。systemd 未有効なら wsl --shutdown が必要）
ssh <ユーザー名>@localhost                    # Windows 側から接続確認（WSL のユーザー名）
```

## サプライチェーン対策の確認

```bash
npm safe-chain-verify               # safe-chain が有効か確認（pnpm / bun / pip でも可）
safe-chain --version                 # safe-chain のバージョン確認
```

公開から 48 時間未満のパッケージは既定で弾かれる。どうしても入れるときは、そのコマンド
1 回だけに Safe Chain の環境変数を付ける（シェルの設定に書かない。Safe Chain 自体は外さない）。

```bash
SAFE_CHAIN_MINIMUM_PACKAGE_AGE_HOURS=0 npm install <pkg>              # 年齢の下限をこの 1 回だけ 0 にする
SAFE_CHAIN_NPM_MINIMUM_PACKAGE_AGE_EXCLUSIONS=<pkg> npm install <pkg>  # npm でこのパッケージだけ年齢検査を除外
SAFE_CHAIN_MINIMUM_PACKAGE_AGE_EXCLUSIONS=<pkg> pip install <pkg>      # pip など npm 以外の除外
```
