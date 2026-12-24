# kakoi の運用と保護範囲

`codex` は kakoi（<https://github.com/ba0918/kakoi>）の隔離の中で起動する。
境界を組み立てるのは kakoi 本体で、dotfiles 側が持つのは起動シム・プロファイル・
代替コマンドの 3 つ。

## 導入

`mise/config.toml` の `[tools]`（`github:ba0918/kakoi`）で導入する。
自分がリリースするので `minimum_release_age` は per-tool で 0d。run-if-present と同じく
github backend なので、aqua registry を通る AI CLI と違い cosign 検証は無い。
GitHub Artifact Attestations はリリースに付いていれば検証され、無ければ digest / checksum の照合だけになる。
clone から `cargo install` した版が `~/.cargo/bin` に残っていると fish では先に当たる
（fish の PATH は `~/.cargo/bin` が mise の installs ディレクトリより前。
`ai/claude/conf.d/40-env.json` の `env.PATH` は逆で mise の shims が先）。
`cargo uninstall kakoi` で消す。mount namespace を組む `bwrap` は
`[bootstrap.packages]` の `apt:bubblewrap` で導入する。入れる前に `codex` を打つと、
シムは最終行の `exec kakoi` に届いて `not found` の終了コード 127 で落ちる
（シムは本体の不在を自分では見ない）。

### 旧名 process-wrap からの移行

kakoi は 0.2.0 で process-wrap から改名した。旧名との互換は無く、環境変数
`PROCESS_WRAP` / `PROCESS_WRAP_SHIM_OFF`、設定ディレクトリ `~/.config/process-wrap/`、
共有ディレクトリ `/tmp/process-wrap` はどれも読まれない。旧名の頃に apply 済みのマシンでは、
`mise install` と `mise bootstrap dotfiles apply` で新しい名前の側がそろった後も、次が残る。

- `~/.config/process-wrap/secrets/gh-token`: 下の「GitHub トークン」の手順で
  `~/.config/kakoi/secrets/` へ移す。移すまで隔離の中に token は入らない
- `~/.config/process-wrap/profile/default.toml` と `~/.local/lib/process-wrap/`:
  もう読まれない配布物。`[dotfiles]` の宣言から外れたので unapply では消えず、手で消す
- mise が入れた旧ツール `github:ba0918/process-wrap`: `[tools]` から外れても自動では消えない。
  `mise uninstall --all github:ba0918/process-wrap` で消す（`mise prune` は無関係の
  ツールまで消すので使わない）
- fish のユニバーサル変数 `fish_user_paths` に残る旧シムのディレクトリ
  （`config.fish` の `fish_add_path` が足したもの）: 実在しないので害は無いが、
  `set -U fish_user_paths (string match -v -- '*/ai/process-wrap/shim' $fish_user_paths)` で外す
- `/tmp/process-wrap`: 何も読まないので放置してよい

## 起動経路と PATH

`codex` は `ai/kakoi/shim/codex` を経由して起動する。
この起動シムを mise 管理の codex 本体より前に置く方法は、起動元によって異なる。

| 起動元 | 設定箇所 | 理由 |
|---|---|---|
| 対話 fish | `mise/config.toml` の `env._.path` | mise が PATH を組み直しても起動シムを先頭に保つ |
| 非対話 fish | `config.fish` の `fish_add_path` と `mise activate fish --shims` | 対話用 hook-env が走らない経路でも起動シムとツールを解決する |
| Claude Code の Bash tool / hook / statusLine | `ai/claude/conf.d/40-env.json` → `build-settings` → settings.json | fish を通らないため、生成済みの `env.PATH` を使う |
| 隔離内の Codex / hook | 起動元の PATH とプロファイルの `env.path-prepend` | PATH を継承し、画像ペースト用の代替コマンドの場所だけを追加する |

Claude Code 用 PATH の先頭は、次の順序に固定する。

```text
$DOTFILES_ROOT/ai/kakoi/shim
$HOME/.safe-chain/shims
$HOME/.local/share/mise/shims
$HOME/.safe-chain/bin
```

起動シムが mise より後ろなら Codex が隔離を、Safe Chain の shims が後ろなら
パッケージマネージャが検査を素通りする。Safe Chain 本体が PATH に無い場合も、
シムは警告して未保護のコマンドへ進む。本体を mise より後ろに置くのは、
そのディレクトリに増えた実行ファイルで mise 管理の版を覆わないため。
`build-settings` は順序が崩れていれば書き込まずに失敗する。
検査対象の定義は [Safe Chain の仕様](spec/safe-chain-path.md)を参照。

Codex の hook で `run-if-present` を使うには、起動元の PATH で解決できる必要がある。
kakoi 自体は mise のディレクトリを追加しない。
`which codex` が mise の installs ディレクトリを返したら起動シムを経由していない。
具体的な確認・復旧手順は [トラブル対応](troubleshooting.md#claude-path)を参照。

Safe Chain の `~/.safe-chain/certs` は `hide` で隔離専用の書ける一時領域にする。
短命な CA の更新を可能にし、ホストの証明書・秘密鍵は共有しない。
本体とシムは既定の読み取り専用を維持する。隔離を終了すると一時証明書は消える。
DB キャッシュの保存先はこの例外に含まれず、保存できない場合は再取得の警告が出ることがある。

## 起動シムと保護の限界

このシムディレクトリはプロファイルの `ro` にも載せてあるので、dotfiles をワークスペースに
して起動しても隔離の中からその場で書き換えられない（守りは部分的で、祖先ディレクトリの
改名による差し替えは残る。仕様 5.6 節）。
ただし dotfiles をワークスペースにすると、ホストが起動のたびに読む `mise/config.toml`
（シムを PATH の先頭に置く `env._.path` を持つ）と `fish/.config/fish/config.fish`、
ホストの Claude Code が `~/.claude/rules` / `~/.claude/agents` / `~/.claude/output-styles`
のリンク越しに読む指示文書（リンク先は `ai/shared/` と `ai/claude/` 配下）も `rw` の中に
入り、隔離の中から書き換えられる。この checkout の実体までプロファイルの `ro` に
載せるのは、ホストが人の目を通さず実行するコード（シムと `ai/shared/hooks`）だけで、
これらを `ro` にするとそれらのファイルを編集する作業ができなくなるので塞いでいない。
防波堤は、apply や新しいシェルを開く前に `git diff` を見ること。
シムは kakoi 同梱の雛形（`examples/shim/codex`）の写し。取り込みは、導入した版のタグの
雛形と 1 バイトも違わない写しから始める（`v0.2.0` は導入した版に読み替える）。

```bash
curl -fsSL https://raw.githubusercontent.com/ba0918/kakoi/v0.2.0/examples/shim/codex |
  cmp - ai/kakoi/shim/codex
```

それ以後に手を入れてよいのは冒頭のツール節にある
2 つの一覧（下の「素通しは許可リストだけ」）だけで、本体はいつでも雛形と一致させたまま
にする。雛形が更新されたら写し直したうえで、その 2 つの一覧を入れ直す。

## 素通しは許可リストだけ

既定ではすべての呼び出しが隔離に入る。`--help` も `--version`
も例外ではなく、サブコマンドを見て隔離の要否を決める分岐も無い。外れるのは
`KAKOI_SHIM_OFF=1` を付けたときと、シム冒頭の許可リストに名前を足したときだけで、
許可リストは空で配っている。フラグ無しの一覧には `queue` だけを入れてある
（`codex queue` は `--dangerously-bypass-approvals-and-sandbox` を拒否する。隔離には入る）。
`app-server` / `mcp-server`
（Claude Code の codex plugin 経由の実行）も同じく隔離に入る。壊れたときにどちらの一覧へ
名前を足すか、あるいはどちらでもなくプロファイルを直すかは、シムのヘッダーにある表に従う。

## プロファイル

境界の中身（`rw` / `rw-file` / `ro` / `hide`、`.env` の走査、
ネットワーク、環境変数、秘密、git の URL 書き換え）はプロファイルが持つ。正本は
`ai/kakoi/profile/default.toml` で、`mise bootstrap dotfiles apply` が
`~/.config/kakoi/profile/default.toml` に実体として書き出す（template モード）。
symlink で配らないのは、設定ディレクトリのファイルが `rw` の中を通る symlink だと、
dotfiles をワークスペースにした起動が仕様 5.6 節の検査で止まるため。直したら apply し直す。
`kakoi init` は使わない（配布後は `profile/default.toml` が既にあるので、
仕様 4.1 節どおり `init` は種類 `path` の診断で止まる）。プロファイルが `ro` に載せる
`~/.claude/CLAUDE.md`・`~/.codex/hooks.json` の 2 つも `[dotfiles]` から template で
実体を配る（`ro` が効くのは
symlink を解決した実体なので、`rw` の `~/.claude` / `~/.codex` の直下に残るリンクの名前は
隔離の中から消して通常ファイルに差し替えられる。仕様 5.6 節・6.2 節）。
hooks は個別リンクで配るが、配布先の親ディレクトリとリンク先 `ai/shared/hooks` を
両方 `ro` にする。前者はリンクの差し替え、後者はリンク越しの書き換えを防ぐ。
rules / agents / output-styles のリンク先は `ro` に含めず、上の保護の限界として扱う。

既に apply 済みのマシンでは、この 3 つが旧方式の symlink のまま残っていることがある。
apply の後に実体へ置き換わったかを確かめる手順と、リンクが残ったときの直し方は
[トラブル対応](troubleshooting.md#regular-files) を参照。

### 外部モデル用のプロファイル

他社のモデルに opencode 経由で作業を渡すときは、`--profile external-review`
（正本 `ai/kakoi/profile/external-review.toml`、配り方は default.toml と同じ）を使う。
default.toml は claude / codex を中で動かす前提なので、`~/.claude` と `~/.codex` が
読み書きでき、`GH_TOKEN` も入る。`opencode run --auto` はシェルの実行も自動で許可するため、
その上では会話履歴や認証情報を読んでモデルの提供元へ送れてしまう。
kakoi には下の段の項目を消す手段が無く、policy ファイルを重ねても `GH_TOKEN` や
`rw` を取り除けないので、差分ではなく独立したプロファイルとして持つ。

default.toml との違いは、`~/.claude`・`~/.claude.json`・`~/.codex`・`~/.config` を
隠す（`~/.config/opencode` だけ読み取り専用で戻す）、`[secrets]` を持たない、
`ai/shared/deny-patterns.yaml` の directories にある場所を残らず隠す、`ORCA_*` を消す、
ネットワークを `filtered` にしてモデルの提供元だけへ絞る、の 5 点。
許可しているのは ChatGPT のサインインで使う `chatgpt.com` と、トークン更新の
`auth.openai.com` の TCP 443 番だけ（`filtered` には pasta と nft が要る）。
許可の外の名前は中から名前解決できない。許可が足りないと opencode は
エラーにならず止まったままになるので、別のプロバイダを使うときや席が固まったときは
まず許可を疑う。
作業場所を書かせないときは `ai/kakoi/policy/readonly-workspace.toml` を重ねる:

```bash
kakoi --profile external-review --policy-file ai/kakoi/policy/readonly-workspace.toml -- opencode run --standalone --auto ...
```

残る露出: opencode は `~/.local/share/opencode/auth.json`（opencode に設定した全プロバイダの
キー）を読まないと動かないので、これは中から読める。隠した場所以外のホームは読み取り専用で見える。
名前付きのプロファイルは組み込みの既定へ落ちないので、apply 前に使うと終了コード 125 で止まる。

### 作業用のプロファイル

agentic-connector の席の `investigate`（調査の委譲）と `implement`（実装の委譲）は、
エージェントの系統ごとの作業用プロファイルで起動する。正本は `ai/kakoi/profile/` の
`opencode-work.toml`・`claude-work.toml`・`codex-work.toml`・`agy-work.toml`・`dsh-work.toml` で、配り方は
default.toml と同じ。`implement` はそのまま、`investigate` は
`ai/kakoi/policy/readonly-workspace.toml` を重ねて作業場所を読み取り専用にする。
席の側の設定は [コマンド](commands.md#agentic-connector-の席) を参照。

default.toml を土台にした独立のプロファイルで、レビュー用（`*-review`、`external-review`）の
ように見せる場所を列挙する方式ではない。境界は次のとおり。

- 書ける: 作業場所（ワークスペース、worktree、共有の `.git`）、`/tmp/kakoi`、パッケージの
  キャッシュ（`~/.cache`、`~/.cargo/registry`、`~/.cargo/git`、`~/.npm`、`~/.bun/install/cache`）、
  そのエージェント自身の状態（opencode は `~/.local/share/opencode` と `~/.local/state/opencode`、
  Claude Code は `~/.claude`、Codex は `~/.codex`、agy は `~/.gemini/antigravity-cli`、DSH は `~/.dsh`）
- 読み取り専用: そのエージェントの指示と設定、default.toml と同じくホストが実行するこの
  リポジトリの場所（`ai/kakoi/shim`、`ai/shared/hooks`、`npm`、`bun`、`pnpm`）
- 隠す: default.toml が隠す場所、`ai/shared/deny-patterns.yaml` の directories にある場所、
  ほかのエージェントの状態と認証情報（`~/.claude`、`~/.claude.json`、`~/.codex`、`~/.gemini`、
  `~/.dsh`、`~/.pi`、opencode の 2 つのうち自分以外）、`~/.config`、シェルや REPL の履歴
  （`~/.bash_history`、`~/.zsh_history`、`~/.python_history`、`~/.node_repl_history`、`~/.lesshst`、
  `~/.viminfo`、`~/.local/share/fish`、`~/.local/share/atuin`、`~/.local/state/nvim/shada`）。
  `~/.local/share/fish` には fish の履歴ファイルしか無く（設定は `~/.config/fish`）、隠した
  ディレクトリは空で書けるので、中で起動したシェルも動く
- `~/.config` から読み取り専用で戻すのは、測定で必要と分かったものだけ: `~/.config/git`
  （コミットの作者、グローバルの ignore と attributes、pre-commit hook のテンプレート）、
  `~/.config/secretlint`（pre-commit hook が使う secretlint と設定）、
  `~/.config/pnpm`（minimumReleaseAge を持つ設定）。opencode は `~/.config/opencode`、
  Claude Code と Codex は hook が読む `~/.config/command-guardian` も戻す。mise は `~/.config/mise`
  無しで動く
- 環境変数: default.toml と同じく引き継ぎ、認証情報の変数を消す。加えて、起動したセッションの
  識別子（`CLAUDECODE`、`CLAUDE_*`、`CODEX_COMPANION_*`、`HC_*`、`ORCA_*`）を消す
- `[secrets]` と `[git.instead-of]` は持たない。GitHub のトークンが入らないので、default.toml の
  force push と `gh` のガードも外した。コミットの hook を飛ばさせない git のガードは残す
  （中からのローカルのコミットは通る。push は委譲した側が行う）
- DSH の席の `investigate` と `implement` は `ai/dsh/acp-patches/work.yml` を重ね、DSH 自前の
  シェルのサンドボックスを外す（`sandbox-policy` の `mode` を `danger-full-access`、`approval` の
  `policy` を `never` にする。DSH の `danger-full-access` プリセットと同じ組み合わせ）。
  このサンドボックスは `/dev` を作り直すので kakoi のガードの表（`/dev/kakoi-guard/table`）が
  見えなくなり、ガードの対象のコマンドが終了コード 126 で止まった。また `~/.safe-chain/certs` が
  読み取り専用になり `npm install` が通らなかった（2026-12-16、dsh-deepseek で測定）。
  ここでは kakoi が境界になる。`review` はこのファイルを使わず、DSH のサンドボックスを残す
- Codex の席の `investigate` と `implement` は codex-acp の `INITIAL_AGENT_MODE` を
  `agent-full-access` にし、Codex 自前の承認とサンドボックスを使わない。kakoi のシムが
  `--dangerously-bypass-approvals-and-sandbox` で codex を起動するのと同じく、kakoi が境界になる。
  `review` は `read-only` のままにする（席の `permission: allow` の下で、コマンドは実行でき、
  作業場所への書き込みは失敗し、回答は返る。2026-12-24、codex-acp 2.17.0 で測定）。`CODEX_PATH` は
  mise 管理の codex の実体を指す（アダプタ同梱の古い Codex を使わせないため。シムを指すと
  kakoi をもう一度起動する）。`codex-review` は環境変数を消して `PATH` を絞るので、hook が呼ぶ
  `command-guardian` と `run-if-present` の install ディレクトリを `PATH` に足している
- opencode-work は `~/.local/state/opencode/service.json` も隠す。ここにはホストで動く opencode の
  バックグラウンドサービスのアドレスとパスワードがあり、そのサービスは隔離の外で動く。
  `opencode acp` は自分専用のサーバーを起動するので、このファイルは要らない
  （2026-12-16、opencode 2.5.1 で測定）

ネットワークは所有者の判断で制限しない（`[network] mode = "host"`）。Web で最新の情報を
調べることと、依存を入れることのため。その代わり、中から読めるものは外へ送れる。残る露出:

- そのエージェント自身の認証情報と会話履歴（opencode の `auth.json` にある全プロバイダのキー、
  Claude Code の `~/.claude` にあるサインイン情報と、委譲した側を含む全セッションの記録、
  Codex の `~/.codex` にあるサインイン情報と全セッションの記録など）
- 隠した場所以外のホーム。`~/.gitconfig`、`~/.local/share`（履歴を除くアプリのデータ）、
  `~/.apm`、`~/ghq` と `~/develop` の checkout など
- `~/.local/state/leak-terms.txt`（環境固有語の一覧）。pre-commit hook はこれが無いとコミットを
  拒否するので、中からのコミットのために隠さない
- ホストの 127.0.0.1 で待ち受けている TCP のサービスすべて。ほかのエージェントの
  ローカルサーバーや opencode のバックグラウンドサービスも含む。そのため `investigate` の
  読み取り専用は隔離の中のプロセスに対する境界で、ホストのサービスを経由した書き込みまで
  防げるとは限らない（各サービスの認証は未確認）

`~/.config/secretlint` は symlink ではなく実体のディレクトリで配る（`mise/config.toml` の
`[dotfiles]`）。kakoi の項目はリンク先に効くので、symlink のままだとリンクの名前が隠した
`~/.config` の中に現れず、pre-commit hook が secretlint を見つけられずにすべてのコミットを拒否した。

`investigate` で作業場所を `/tmp/kakoi` の下に置くと、kakoi は `.env` の走査の起点を理由に起動を
拒否する（`external-review` と読み取り専用の組み合わせでも同じ）。作業場所はホームの下などに置く。

## GitHub トークン

`gh auth login` の認証情報（`~/.config/gh`、全リポジトリ +
workflow + gist に届く OAuth token）はプロファイルが隠す。代わりに
`~/.config/kakoi/secrets/gh-token` に置いた **fine-grained PAT** を、プロファイルの
`[secrets]` の `GH_TOKEN` が隔離の中へ渡す。置き場所は `init` を使えないので手で作る:

```bash
mise bootstrap dotfiles apply                  # 先にプロファイルを配る
mkdir -m 700 ~/.config/kakoi/secrets
# 旧名 process-wrap の頃に置いた token があれば移す（無ければ新しい PAT をここに置く）
mv ~/.config/process-wrap/secrets/gh-token ~/.config/kakoi/secrets/gh-token
```

`~/.config/gh` を意図的に un-hide する手段は用意していない。箱の中では環境変数も
本物の `gh` バイナリも見えるので、中に入った token を中で絞ることはできない。
境界は **token に GitHub 側が付ける権限**そのもので、Free プランの private
リポジトリは ruleset を張れないため、main への直 push / force push も通る。
`gh` / `git` から見える権限の実測は次の通り（2026-08-31 時点、
個人所有の private リポジトリで確認）:

| 操作 | 結果 | 止めているもの |
|---|---|---|
| ブランチ push、`gh pr create` / `view` / `merge`、`gh issue create` / `comment` / `close` | 通る | — |
| main への force push | 通る | なし（ruleset は Free の private では使えない） |
| `gh issue delete` | 通る | なし（所有者は admin 扱い） |
| `.github/workflows/` を含む push | 拒否 | token に Workflows 権限が無い |
| リポジトリ設定の変更（`gh api -X PATCH repos/...`） | 拒否 | token に Administration 権限が無い |
| gist 作成 | 拒否 | token に gist 権限が無い |
| `gh pr checks` | 失敗 | fine-grained PAT には Checks 権限自体が存在しない（`gh run list` / `gh run view --log` で代替） |

token ファイルが無ければ警告が 1 行出るだけで、GitHub の認証情報は一切入らない。
中身が空なら起動を拒否する。ホストのシェルに `GH_TOKEN` / `GITHUB_TOKEN` が
設定されていても箱には入らない（プロファイルの `env.unset` が名前で落とし、秘密の
段が同名の変数を先に消す）。token を入れるときは `~/.ssh` が隠れているため、
`git@github.com:` / `ssh://git@github.com/` の remote をプロファイルの
`[git.instead-of]` で HTTPS に読み替える（ホストの `.gitconfig` は触らない）。token は
`gh auth git-credential`（`.gitconfig` の credential helper）経由で git にも渡る。

上の表で「なし」になっている操作（main への force push、`gh issue delete`）は、
トークン側ではこれ以上絞れない。代わりにプロファイルの `[[commands.guard]]` が、
隔離の中で PATH から起動された `git` / `gh` のうち次の使い方を終了コード 126 で止める。
force push（`--force` 系のフラグ、`--mirror`、`+` で始まる refspec）、git の別名
（`-c alias.*`、`git config alias.*`。別名で force push を包む迂回を塞ぐ）、GitHub 上の
削除と archive（`gh issue delete`、`gh repo delete` / `archive`、`gh release delete` /
`delete-asset`、`gh api -X DELETE`）、commit / push の hook の飛ばし（`--no-verify`、
commit の `-n`、`LEFTHOOK` / `LEFTHOOK_BIN` / `LEFTHOOK_EXCLUDE` や `HK` / `HK_SKIP_*` /
`HK_FILE` / `HK_CONFIG_DIR` / `HK_STASH` の環境変数、`core.hooksPath` の書き換え）。
hook は secretlint と lint とテストを回すので、
飛ばすと秘密や壊れた変更が履歴やリモートへ届く。規則は `guard-absolute-path` で
`/usr/bin/git` のような絶対パスでの起動も見張り、見張りの外にある Debian の2つ目の
git（`/usr/lib/git-core/git` とそこへリンクする `git-commit` 等）は `hide` で起動できなくする。
それでも事故防止の柵で境界ではなく、置き直された本物を書ける場所へ複製して起動する操作や、
`.git/hooks` のファイルを直接消す操作は通る。上の段から規則を消せないので、
このプロファイルで動くすべての起動に効く。各規則の `examples` は読み込みのたびに
検査され、規則が例と食い違うと起動が 125 で止まる。

推奨する token の権限（All repositories）: Contents / Issues / Pull requests を
Read and write、Actions / Commit statuses を Read。Workflows と Administration は
付けない。有効期限が切れたら同じファイルに置き直す。

## WSL の interop

`.exe` を実行すると binfmt_misc が `/init` を呼び、`/run/WSL` の
ソケット経由で **Windows 側にプロセスを起動する**。生まれたプロセスは隔離の
外で動き、`\\wsl$` 経由で distro 全体を読めるので、ドライブを隠すだけでは
（`.exe` を持ち込めば）抜けられる。そのためプロファイルは `/run/WSL` も隠して
interop 自体を切っている。

## 画像ペースト

codex の画像ペースト（Ctrl+V）は WSL ではこの interop に依存している。
codex のプロセス内クリップボード読み出しは WSLg では成功せず（compositor が出すのは
`image/bmp` で codex は `image/png` を要求する）、`powershell.exe` に
`Get-Clipboard -Format Image` を実行させて `C:\...` を `/mnt/c/...` に読み替える
フォールバックへ必ず落ちる。隔離の中ではその要求だけを
`~/.local/lib/kakoi/bin/powershell.exe` が肩代わりする。正本は
`ai/kakoi/bin/powershell.exe` で、プロファイルと同じく template で実体を配り、
プロファイルの `env.path-prepend`（`~/.local/lib/kakoi/bin`）が隔離の中でだけ
PATH の先頭に足す。apply したら
`test -x ~/.local/lib/kakoi/bin/powershell.exe` で実行ビットを確かめ、
落ちていれば `chmod +x` する。clipboard2path-wsl のデーモンが
`$XDG_RUNTIME_DIR/clipboard2path/latest.png` に保存した画像を、`hide` で空の書ける
ディレクトリに差し替わっている `/mnt/c` 配下へコピーし、codex が期待する `C:\` 形式の
パスを返す。`/run/user` は隠しているので、読み出し元だけプロファイルの `ro` に
`/run/user/1000/clipboard2path` として名指しで戻してある。
`Get-Clipboard -Format Image` 以外の PowerShell 呼び出しは拒否する。

## 検証

境界の検証は kakoi 側のテスト（kakoi の checkout で `cargo test`）。
dotfiles 側にハーネスは持たない。シムの写しを本物の codex を動かさずに確かめる手順は、
シムのヘッダーに書いてある（PATH の先頭に stand-in を 2 つ置き、シムが何を決めたかを
印字させる）。
