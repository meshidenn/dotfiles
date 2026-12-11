#!/bin/bash
# Nix・sudo・ネットワークを使わずに共通設定を配置する
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "$0")/.." && pwd)"
dry_run=false
install_ai=false

fail() {
    echo "エラー: $*" >&2
    exit 1
}

for option in "$@"; do
    case "$option" in
        --dry-run) dry_run=true ;;
        --install-ai) install_ai=true ;;
        --help|-h)
            echo "使い方: ./setup.sh --portable [--dry-run] [--install-ai]"
            echo "--dry-run     変更予定だけを表示する"
            echo "--install-ai  設定配置後に Claude Code / Codex / Antigravity CLI を導入する"
            exit 0
            ;;
        *) fail "不明なオプション: $option" ;;
    esac
done

case "${HOME:-}" in
    /*) [ "$HOME" != / ] || fail "HOME に / は指定できません。" ;;
    *) fail "HOME にホームディレクトリの絶対パスを指定してください。" ;;
esac
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
case "$config_dir" in
    /*) ;;
    *) fail "XDG_CONFIG_HOME は絶対パスで指定してください。" ;;
esac

# Bash が実際に読む login profile を使う。既存 .profile は POSIX 構文を保つ
profile="$HOME/.bash_profile"
for candidate in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
    if [ -e "$candidate" ] || [ -L "$candidate" ]; then
        profile="$candidate"
        break
    fi
done

git_config="$HOME/.gitconfig"
# 両方ある場合、Git が先に読む XDG 側へ追加して既存設定の優先順位を保つ
if [ -e "$config_dir/git/config" ] || [ -L "$config_dir/git/config" ]; then
    git_config="$config_dir/git/config"
fi
tmux_config="$HOME/.tmux.conf"
if [ ! -e "$tmux_config" ] && [ ! -L "$tmux_config" ] &&
    { [ -e "$config_dir/tmux/tmux.conf" ] || [ -L "$config_dir/tmux/tmux.conf" ]; }; then
    tmux_config="$config_dir/tmux/tmux.conf"
fi

link_sources=(
    "$DOTFILES_DIR/home/files/bash"
    "$DOTFILES_DIR/home/files/git.conf"
    "$DOTFILES_DIR/home/files/tmux.conf"
    "$DOTFILES_DIR/home/files/starship.toml"
    "$DOTFILES_DIR/home/files/git-ignore"
)
link_targets=(
    "$config_dir/dotfiles/bash"
    "$config_dir/dotfiles/git.conf"
    "$config_dir/dotfiles/tmux.conf"
    "$config_dir/starship.toml"
    "$config_dir/git/ignore"
)

# Nix / Stow などが所有するファイルやディレクトリを経由して書き換えない
check_parents() {
    local parent
    parent="$(dirname "$1")"
    while [ "$parent" != / ] && [ "$parent" != "$HOME" ]; do
        [ ! -L "$parent" ] || fail "親ディレクトリが symlink です: $parent"
        if [ -e "$parent" ]; then
            [ -d "$parent" ] && [ -w "$parent" ] || fail "書き込みできないディレクトリです: $parent"
        fi
        parent="$(dirname "$parent")"
    done
}

begin_marker='# >>> dotfiles portable >>>'
end_marker='# <<< dotfiles portable <<<'
has_block() {
    [ -f "$1" ] && grep -Fqx "$begin_marker" "$1"
}

# すべての衝突を検査してから書き込みを始める
for ((i = 0; i < ${#link_targets[@]}; i++)); do
    target="${link_targets[$i]}"
    check_parents "$target"
    if [ -L "$target" ]; then
        [ "$(readlink "$target")" = "${link_sources[$i]}" ] || fail "配置先が別の symlink です: $target"
    elif [ -e "$target" ]; then
        fail "配置先に既存ファイルがあります: $target"
    fi
done
for target in "$HOME/.bashrc" "$profile" "$git_config" "$tmux_config"; do
    check_parents "$target"
    [ ! -L "$target" ] || fail "既存の symlink は変更しません: $target"
    if [ -e "$target" ]; then
        [ -f "$target" ] && [ -r "$target" ] && [ -w "$target" ] || fail "編集できないファイルです: $target"
        if has_block "$target"; then
            grep -Fqx "$end_marker" "$target" || fail "管理ブロックが未完了です: $target"
        elif grep -Fqx "$end_marker" "$target"; then
            fail "管理ブロックが未完了です: $target"
        fi
    fi
done

for ((i = 0; i < ${#link_targets[@]}; i++)); do
    target="${link_targets[$i]}"
    if [ ! -L "$target" ]; then
        echo "リンク: $target -> ${link_sources[$i]}"
        if ! "$dry_run"; then
            mkdir -p "$(dirname "$target")"
            ln -s "${link_sources[$i]}" "$target"
        fi
    fi
done

# 各設定形式に合わせてパスを引用する
printf -v bash_block '%s\nif [ -r %q ]; then\n    source %q\nfi\n%s' \
    "$begin_marker" "$config_dir/dotfiles/bash/portable.bash" \
    "$config_dir/dotfiles/bash/portable.bash" "$end_marker"
profile_block="$begin_marker
# 対話的な Bash で、まだ .bashrc が読まれていない場合だけ読み込む
case \$- in
    *i*)
        if [ -n \"\${BASH_VERSION:-}\" ] && [ \"\${DOTFILES_PORTABLE_LOADED:-}\" != 1 ] && [ -r \"\$HOME/.bashrc\" ]; then
            . \"\$HOME/.bashrc\"
        fi
        ;;
esac
$end_marker"
git_path="${config_dir}/dotfiles/git.conf"
git_path="${git_path//\\/\\\\}"
git_path="${git_path//\"/\\\"}"
printf -v git_block '%s\n[include]\n    path = "%s"\n%s' "$begin_marker" "$git_path" "$end_marker"
tmux_path="${config_dir}/dotfiles/tmux.conf"
tmux_path="${tmux_path//\\/\\\\}"
tmux_path="${tmux_path//\"/\\\"}"
tmux_path="${tmux_path//\$/\\\$}"
printf -v tmux_block '%s\nsource-file "%s"\n%s' "$begin_marker" "$tmux_path" "$end_marker"

current_tmp=''
trap '[ -z "$current_tmp" ] || rm -f "$current_tmp"' EXIT

add_block() {
    local target="$1" block="$2" position="$3" backup
    if has_block "$target"; then
        return
    fi
    echo "設定を追加: $target"
    if "$dry_run"; then
        return
    fi
    mkdir -p "$(dirname "$target")"
    current_tmp="$(mktemp "${target}.dotfiles-tmp.XXXXXXXX")"
    if [ -f "$target" ]; then
        backup="$(mktemp "${target}.dotfiles-backup.XXXXXXXX")"
        cp -p "$target" "$backup"
        # 既存ファイルの権限を引き継ぐ
        cp -p "$target" "$current_tmp"
        echo "バックアップ: $backup"
    fi
    if [ "$position" = before ]; then
        {
            printf '%s\n\n' "$block"
            if [ -f "$target" ]; then cat "$target"; fi
        } > "$current_tmp"
    else
        {
            if [ -f "$target" ]; then cat "$target"; fi
            printf '\n%s\n' "$block"
        } > "$current_tmp"
    fi
    mv "$current_tmp" "$target"
    current_tmp=''
}

add_block "$HOME/.bashrc" "$bash_block" after
add_block "$profile" "$profile_block" after
# 既存の user.name / email / credential 設定を共通設定より優先する
add_block "$git_config" "$git_block" before
add_block "$tmux_config" "$tmux_block" after

if "$install_ai"; then
    if "$dry_run"; then
        echo "AI CLI のインストーラを実行予定（ネットワーク接続が必要）"
    else
        /bin/bash "$DOTFILES_DIR/scripts/install-ai.sh"
    fi
fi
if "$dry_run"; then
    echo "配置予定の確認が完了しました。ファイルは変更していません。"
else
    echo "portable 設定の配置が完了しました。新しい Bash セッションから設定が有効になります。"
fi
