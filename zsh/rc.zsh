# vim: set filetype=zsh tabstop=2 shiftwidth=2 expandtab :
# shellcheck disable=all
# No source guard.
# typeset -gA _sourced; [[ -n ${_sourced[${${(%):-%x}:A}]-} ]] && return; _sourced[${${(%):-%x}:A}]=1

# どうせ .zshrc くらいでしか zsh スクリプト書かないのに、独特の機能や記法が多くてしんどい。

# 無名関数の中で source しないこと。読まれる側の `typeset`がローカル変数になってしまう
# man:zshparam(1)#REPLY “REPLY: This parameter is reserved by convention to pass string values between shell scripts and shell builtins in situations where a function call or redirection are impossible or undesirable. ”

# 配列は 1-index
# (N-/) のような、glob の後ろの括弧は絞り込み条件
# ${(t)foo} のような、${ の直後の括弧は（プロンプト？）展開の指定

pushd -q ${${(%):-%x}:A:h} || return
. ./rc-paths.zsh
. ./rc-functions.zsh
. ./rc-completions.zsh
. ./rc-prompt.zsh
. ./rc-keybindings.zsh
popd -q || return

# Visual editor (that is, a full-screen editor, not a line editor).
export VISUAL="edw"
# Line editor.
export EDITOR="$VISUAL"
export GIT_EDITOR="$VISUAL"
export SVN_EDITOR="$VISUAL"
export SUDO_EDITOR="$VISUAL"
export FCEDIT="$VISUAL"
# Mac で、$PATH 上に GNU の less があればそちらを使うように
export PAGER=less

# ==========================================================================
#region グローバル変数

# TMPDIR: This variable shall represent a pathname of a directory made available for programs that need a place to create temporary files. — Environment Variables https://pubs.opengroup.org/onlinepubs/9699919799/basedefs/V1_chap08.html
: "${TMPDIR:=/tmp}"
t="$TMPDIR"
T="$t"

d="$HOME"/doc
doc="$d"
D="$d"

y="$doc"/$(date +%Y)
Y="$y"

# Anonymous function — zsh: 9 Functions https://zsh.sourceforge.io/Doc/Release/Functions.html
() {
  local year
  for year in $(seq 2020 2030)
  do
    eval y$year="$doc"/$year
    # ${year: -2} は bash/zsh の拡張機能で、文字列の末尾から2文字を取得する (POSIX sh には無い)
    #
    # "Note that a negative offset must be separated from the colon by at least one space to avoid being confused with the ':-' expansion."
    #
    # — Shell Parameter Expansion (Bash Reference Manual) https://www.gnu.org/software/bash/manual/html_node/Shell-Parameter-Expansion.html
    eval y${year: -2}="$doc"/$year
  done
}

dl="$HOME"/Downloads

#endregion

# ==========================================================================
#region Zsh の設定

# コマンドラインヒストリのサイズ設定
HISTFILE="$HOME"/.zsh-history
HISTSIZE=100000
SAVEHIST=1000000

# 入力されたコマンドラインは、incremental にヒストリに入るようになる
setopt inc_append_history

# zsh セッション間で、コマンド履歴を共有しないように
unsetopt share_history

# パスにマッチしない `*` は文字列として許容する
setopt nonomatch

# ワイルドカードの全展開ではなく、候補を表示するのみにする
setopt GLOB_COMPLETE
# よく分からない // zsh.d/zshrc at master · clear-code/zsh.d https://github.com/clear-code/zsh.d/blob/master/zshrc
## 補完方法の設定。指定した順番に実行する。
### _oldlist 前回の補完結果を再利用する。
### _complete: 補完する。
### _match: globを展開しないで候補の一覧から補完する。
### _ignored: 補完候補にださないと指定したものも補完候補とする。
### _approximate: 似ている補完候補も補完候補とする。
### _prefix: カーソル以降を無視してカーソル位置までで補完する。
# zstyle ':completion:*' completer _oldlist _complete _match _ignored _approximate _prefix


zstyle ':completion:*' matcher-list 'm:{[a-z]}={[A-Z]}'

# zshのcompinitに指定してるautoloadのオプション -Uz について | by ルク | Medium https://medium.com/@rukurx/zsh%E3%81%AEcompinit%E3%81%AB%E6%8C%87%E5%AE%9A%E3%81%97%E3%81%A6%E3%82%8Bautoload%E3%81%AE%E3%82%AA%E3%83%97%E3%82%B7%E3%83%A7%E3%83%B3-uz-%E3%81%AB%E3%81%A4%E3%81%84%E3%81%A6-ad471efd84c3

# どうも自前補完スクリプトの autoload ができたりできなかったりしている間に、できてしまった…。
# fpath と autoload の順序とかか？ もういいや、これでとりあえず様子を見る

#endregion
