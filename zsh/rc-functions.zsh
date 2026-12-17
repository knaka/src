# vim: set filetype=zsh tabstop=2 shiftwidth=2 expandtab :
# shellcheck disable=all

# function も alias も機能的には違いはないので、皆ここへ入れる

# これも、unfuction, autoload 以外は別スクリプトで良いかも
zreload() {
  if test "${1+SET}" = SET
  then
    file="$(zfn "$1")"
  else
    file="$(zfn)"
  fi
  local basename
  basename="$(basename "$file")"
  local func_name=${basename%.*}
  unfunction "$func_name" || :
  autoload -Uz +X "$func_name"
}

export HOMEBREW_NO_AUTO_UPDATE=1

attach() {
  case "$TERM" in
    (screen|tmux-*) return;;
  esac
  screen -r || :
  tmux attach || :
  return 1
}

alias 1p=/opt/homebrew/bin/op
alias 1psignin='eval $(/opt/homebrew/bin/op signin)'
# alias any-apply='command brew-apply && command gobin-apply && command npm-apply && PATH=$PATH'
alias brew-apply='command brew-apply && PATH=$PATH'
alias brew-upgrade='command brew update && command brew upgrade && PATH=$PATH'
alias claude='launch-claude'
alias cls=clear
alias ll='ls -l'
alias ptd='echo $PTD' # Print Project-Top Directory
# alias r='command r'
alias rl='readlink'
# alias t="launch-task"
# alias task="launch-task"
# alias git='mygit'

# ! which tac >/dev/null && alias tac="tail -r" || :

# 何かおかしいので、一旦外す
# alias go="command go-wrap"
#alias go-install='command go-install && PATH=$PATH'
#alias go-apply='command go-apply && PATH=$PATH'

aws-switch-profile() {
  AWS_PROFILE="$(command aws-switch-profile "$@")"
  if test -n "$AWS_PROFILE"
  then
    export AWS_PROFILE
  else
    unset AWS_PROFILE
  fi
}

oci-switch-profile() {
  OCI_PROFILE="$(oci_switch_profile "$@")"
  if test -n "$OCI_PROFILE"
  then
    export OCI_PROFILE
  else
    unset OCI_PROFILE
  fi
}

# $PATH 上のコマンドキャッシュの更新。zsh は、$PATH を更新するまではコマンド補完用テーブルを更新しない（逆に言えば、補完時には走査が入らないので良いとも言える）
# shell - How does lookup in $PATH work under the hood? - Unix & Linux Stack Exchange https://unix.stackexchange.com/questions/332948/how-does-lookup-in-path-work-under-the-hood
alias scanpath='PATH=$PATH'
alias sourcerc='. ~/.zshrc; PATH=$PATH'

# 元の tty 設定を、復元のために保持しておく
original_tty="$(stty -g)"

# tty 設定を復元する
restoretty() {
  reset
  stty "$original_tty"
}
