# 対話シェルだけに共通設定を適用する
case $- in
    *i*) ;;
    *) return ;;
esac

HISTCONTROL=ignoreboth
HISTSIZE=1000
HISTFILESIZE=2000
shopt -s histappend checkwinsize
set -o vi

# GNU ls がある環境だけ色指定を使う
if ls --color=auto -d . >/dev/null 2>&1; then
    alias ls='ls --color=auto'
    alias ll='ls -alF --color=auto'
    alias la='ls -A --color=auto'
    alias l='ls -CF --color=auto'
else
    alias ll='ls -alF'
    alias la='ls -A'
    alias l='ls -CF'
fi
alias g='git'
alias k='kubectl'
alias gitpp='git pull -r --au && git push'
alias grep='grep --color=auto'
