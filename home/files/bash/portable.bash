# バッチジョブや非対話シェルには影響させない
case $- in
    *i*) ;;
    *) return ;;
esac

# login profile と .bashrc の両方から読まれても初期化は一度だけ行う
if [ "${DOTFILES_PORTABLE_LOADED:-}" = 1 ]; then
    return
fi
DOTFILES_PORTABLE_LOADED=1

source "${BASH_SOURCE[0]%/*}/common.bash"

case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

# 導入済みのツールだけを有効化する
if command -v mise >/dev/null 2>&1; then
    eval "$(mise activate bash)"
fi
if command -v fzf >/dev/null 2>&1; then
    if dotfiles_fzf_init="$(fzf --bash 2>/dev/null)"; then
        eval "$dotfiles_fzf_init"
    elif [ -r "$HOME/.fzf.bash" ]; then
        # --bash がない古い fzf は既存の統合スクリプトを使う
        source "$HOME/.fzf.bash"
    fi
    unset dotfiles_fzf_init
fi
if command -v zoxide >/dev/null 2>&1; then
    eval "$(zoxide init bash)"
fi
if command -v starship >/dev/null 2>&1; then
    eval "$(starship init bash)"
fi
