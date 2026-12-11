#!/bin/bash
# dotfiles ブートストラップ
# 通常は home-manager、--portable は管理者権限なしで共通設定を配置する。
set -e

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"

# portable の分岐は Nix の検出・初期化より先に行う
case "${1:-}" in
    --portable)
        shift
        exec /bin/bash "${DOTFILES_DIR}/scripts/setup-portable.sh" "$@"
        ;;
    --help|-h)
        echo "使い方: ./setup.sh [home-managerのprofile]"
        echo "        ./setup.sh --portable [--dry-run] [--install-ai]"
        exit 0
        ;;
    -*)
        echo "不明なオプション: $1" >&2
        exit 1
        ;;
esac
if [ "$#" -gt 1 ]; then
    echo "home-manager の profile は1つだけ指定してください。" >&2
    exit 1
fi

# ===== 1. Nix (Determinate Systems 版。admin 権限が必要なため手動実行を促す) =====
if ! command -v nix &>/dev/null && [ ! -x /nix/var/nix/profiles/default/bin/nix ]; then
    echo "Nix が見つかりません。先に以下を実行してください:"
    echo "  curl -fsSL https://install.determinate.systems/nix | sh -s -- install"
    exit 1
fi
# このシェルに nix の PATH がなければ読み込む
command -v nix &>/dev/null || . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh

# ===== 2. home-manager 適用 =====
# ホスト名等での自動判別はせず、明示指定(デフォルトは OS で出し分け)
if [ -n "${1:-}" ]; then
    PROFILE="$1"
elif [ "$(uname)" = "Darwin" ]; then
    PROFILE="hiroki-iida@mac"
elif [ "$(uname -m)" = "aarch64" ]; then
    PROFILE="hiroki@linux-aarch64"
else
    PROFILE="hiroki@linux"
fi
echo "Applying home-manager configuration: ${PROFILE}"
# -b backup: 既存ファイルと衝突したら <name>.backup に退避して続行(新規マシンでの初回適用対策)
nix run home-manager -- switch --flake "${DOTFILES_DIR}#${PROFILE}" -b backup

# ===== 3. AI CLI 群(自己アップデート機構を持つため Nix 管理外) =====
/bin/bash "${DOTFILES_DIR}/scripts/install-ai.sh"

echo "Setup complete!"
