#!/bin/bash
# 自己アップデートする AI CLI は Nix 管理外で導入する
set -e
set -o pipefail

echo "setup claude code"
if ! command -v claude &>/dev/null; then
    curl -fsSL https://claude.ai/install.sh | bash
else
    echo "claude already installed, skipping"
fi

echo "setup codex"
if ! command -v codex &>/dev/null; then
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
else
    echo "codex already installed, skipping"
fi

echo "setup antigravity cli"
if ! command -v agy &>/dev/null; then
    curl -fsSL https://antigravity.google/cli/install.sh | bash
else
    echo "antigravity already installed, skipping"
fi
