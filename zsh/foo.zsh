# Source guard: このファイルが 2 回目以降に source されたときは、ここで抜ける
#   _sourced: source 済みのファイルの絶対パスをキーとする連想配列。-g は関数の中から source されてもグローバルにするため。宣言し直しても中身は消えない
#   ${(%):-%x}: このファイルのパス。次の 3 つの組み合わせ
#     %x: プロンプト用の記法で「実行中のコードが書かれているファイル」。`$PS1` に書く `%~`（カレントディレクトリ）などの仲間
#     ${(%)...}: 展開フラグ (parameter expansion flag)。`${` の直後の括弧で、展開結果の加工方法を指定する。`%` は、結果に含まれる `%` 記法を、プロンプトと同じように展開する。文字列の `%x` がここでパスに変わる
#     :-: 変数が空のときの既定値。ここでは変数名自体を書いていないので、常に右側の文字列 `%x` が使われる
#   ${...:A}: 絶対パスにし、シンボリックリンクも解決する。別の書き方のパスで source されても同じキーになる
#   ${_sourced[...]-}: キーがなければ空文字列にする。nounset でエラーにしないため
# — man:zshexpn(1)#Parameter_Expansion_Flags, man:zshmisc(1)#SIMPLE_PROMPT_ESCAPES
# typeset -gA _sourced; [[ -n ${_sourced[${${(%):-%x}:A}]-} ]] && return; _sourced[${${(%):-%x}:A}]=1
# typeset -gA _s; () { "${_s[$1]:=false}" || ! ${_s[$1]} = true; } "${${(%):-%x}:A}" && return;
() { eval "\${$1-false} || ! $1=true"; } _4f32d6d && return

# typeset -gA _sourced; (( _sourced[_BIN_ED_SH]++ )) && return

# typeset -gA _sourced; () { [[ -n ${_sourced[$1]-} ]] || { _sourced[$1]=1; false } } ${${(%):-%x}:A} && return

# このファイルのあるディレクトリに移動する。下の source を、このファイルからの相対パスで書くため
#   :h: パスの最後の要素を取り除いて、ディレクトリ部分だけにする (head)。`dirname` 相当。`:A` より後に付けること。逆順だと、このファイル自体がシンボリックリンクのとき、リンク先ではなくリンクのあるディレクトリになる
# — man:zshexpn(1)#Modifiers
# 
# 注意として、 `setopt pushd_ignore_dups` だと、元の場所に戻れないことがある。スタックに同じディレクトリを重複して積まないオプションなので、すでにこのファイルのディレクトリにいるときなどは、上の pushd で積まれず、popd する分が足りなくなる
#   スタックが空なら `directory stack empty` で失敗する。ほかに積まれたものがあれば、エラーにならずに、そちらへ移動してしまう
# 既定では無効
# — man:zshoptions(1)#PUSHD_IGNORE_DUPS
pushd -q ${${(%):-%x}:A:h} || return
. ./bar.zsh
popd -q || return

# ${${x:+yes}:-no}                        # x が空でなければ yes、そうでなければ no
# ${${x+yes}:-no}                         # x が定義されていれば yes
# ${${${(M)x:#*.zsh}:+zsh}:-other}        # x が *.zsh に一致すれば zsh
# ${a[n>3?1:2]}                           # 数値の条件で、配列 a の要素を選ぶ
# ${(%):-%(?.ok.ng)}                      # 直前のコマンドが成功なら ok

# [[ $x == *.zsh ]]; v=${(%):-%(?.zsh.other)}
[[ $x == *.zsh ]]; () { v=${@[$?+1]} } "$a" "$b"
# v=$(if test "$x" = foo; then echo zsh; else echo other; fi)

# () {
#   if [[ $x == *.zsh ]]; then set -- zsh; else set -- other; fi
#   v=$1
# }

echo Hello, 9ad7cc4
echo abf0dc0 "$_"
