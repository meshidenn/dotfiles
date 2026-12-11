# dotfiles

home-manager (standalone flake) を使った dotfiles 管理(macOS / Linux 両対応)。スパコンなどでは Nix 不要の portable モードも使える。

## セットアップ

```bash
# 1. Nix (Determinate Systems 版) — admin 権限が必要
curl -fsSL https://install.determinate.systems/nix | sh -s -- install

# 2. clone して適用
git clone git@github.com:meshidenn/dotfiles.git ~/dotfiles
cd ~/dotfiles
./setup.sh   # home-manager switch + AI CLI 群のインストール
```

### スパコン・管理者権限のない環境

clone 済みのリポジトリで実行する。`sudo`・`/nix`・Python は不要。通常実行ではネットワークアクセスやツールのインストールを行わない。

```bash
./setup.sh --portable --dry-run  # 配置予定と衝突を確認（書き込みなし）
./setup.sh --portable            # 共通設定を配置
```

新しい Bash セッションを開くと有効になる。リポジトリの配置場所・ユーザー名・ホームのパスは固定しない。配置後は symlink の参照先としてリポジトリを保持すること。

- bash: 共通設定への読み込みを `.bashrc` に追記。施設の `module` 初期化などの既存内容は保持する。login 時に使われる `.bash_profile` / `.bash_login` / `.profile` からも必要に応じて `.bashrc` を読み込む。
- git: 共通設定を include する。既存のユーザー名・メール・credential 設定を優先する。`gh` の credential helper は追加しない。
- tmux: 既存設定に共通設定の読み込みを追加する。既存 `.tmux.conf` がなければ XDG 側の既存設定を使い、両方なければ `.tmux.conf` を作る。
- starship / Git ignore: 共通ファイルへの symlink を配置する。`XDG_CONFIG_HOME` があればその絶対パスを使い、なければ `~/.config` を使う。
- mise / fzf / zoxide / starship: 導入済みのものだけ対話シェルで初期化する。必要なツールは施設の `module` や利用可能なユーザー向けインストーラで別途導入する。

既存ファイルの変更前には、隣に `<ファイル名>.dotfiles-backup.<ランダム文字列>` を作る。再実行では読み込み設定やバックアップを重複追加しない。別管理の symlink や配置先の衝突は、書き込み前にエラーとして止める。既存設定を確認して手動で整理してから再実行する。

AI CLI の導入も行う場合のみ、次を使う（外部への通信が必要）。通常の Nix モードと同じインストーラを使う。AI 設定ディレクトリ・外部 skills の自動配置は Nix モードの管理対象。

```bash
./setup.sh --portable --install-ai
```

## 構成

```
dotfiles/
├── flake.nix          # homeConfigurations: hiroki-iida@mac / hiroki-iida@linux
├── setup.sh           # 通常の Nix モード / --portable の振り分け
├── scripts/
│   ├── setup-portable.sh # 管理者権限なしで共通設定を配置
│   └── install-ai.sh  # 両モード共通の AI CLI インストーラ
├── home/
│   ├── common.nix     # packages, bash, tmux, starship, git, mutable symlink 群
│   ├── darwin.nix     # macOS 差分
│   ├── linux.nix      # Linux 差分(Phase 5 で実機検証予定)
│   └── files/         # bash/, git.conf, tmux.conf, starship.toml, git-ignore（共通設定の正本）
├── agents/.agents/    # クロスエージェント正本: AGENTS.md + 共通 skills
├── claude/.claude/    # Claude Code 設定(~/.claude の実体)
├── gemini/.gemini/    # Gemini CLI 設定(~/.gemini の実体)
├── tests/             # 一時ホームでの portable 動作検証
└── docs/              # nix-migration.md(移行の経緯と Linux 側手順)
```

- **共通設定の変更は `home/files/`**。Nix モードでは switch、portable モードでは次のシェル・ツール起動時に反映する（tmux の既存サーバーは設定の再読み込みが必要）。
- パッケージ・OS 固有設定の変更は `home/*.nix`。Nix 管理の `~/.bashrc` 等は直接編集しない。
- Nix モードの `~/.claude` `~/.agents` `~/.gemini` は書き込み可能な out-of-store symlink(store symlink 化は厳禁)

## 手動で switch する場合

```bash
nix run home-manager -- switch --flake ~/dotfiles#hiroki-iida@mac    # Mac
nix run home-manager -- switch --flake ~/dotfiles#hiroki@linux  # Linux x86_64
```

## 検証

開発用マシンで Python の標準ライブラリだけを使って実行できる。実際のホームや外部ネットワークには書き込まない。

```bash
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -v
```

## 管理されるツール

| ツール | 管理 |
|--------|------|
| [mise](https://mise.jdx.dev/) / [starship](https://starship.rs/) / [fzf](https://github.com/junegunn/fzf) / [zoxide](https://github.com/ajeetdsouza/zoxide) / [uv](https://github.com/astral-sh/uv) / bun / gh / jq | home-manager (`home/common.nix`) |
| [Claude Code](https://claude.ai/claude-code) / Codex / Antigravity CLI | setup.sh(自己アップデート機構があるため Nix 管理外) |
| Claude Code plugins([anthropics/skills](https://github.com/anthropics/skills) / [anthropics/knowledge-work-plugins](https://github.com/anthropics/knowledge-work-plugins) 等の marketplace) | `claude/.claude/settings.base.json` の `extraKnownMarketplaces` / `enabledPlugins` |
| Codex 用 Anthropic スキル(上記2リポジトリから Codex 既存機能と重複しないものを選択) | `flake.nix` の input + `home/codex-skills.nix`(`~/.codex/skills` に配置。更新は `nix flake update anthropic-skills knowledge-work-plugins`) |
