set -o nounset


# ==========================================================================
#region $PATH, $FPATH env var

# -U: 重複する要素を取り除き、最初に出てきたものだけを残す。このファイルを何度 source しても伸びていかない
# 代入した側の変数に -U が付いているかどうかで決まるので、scalar と array の両方に付けておく
# "Note the flag takes effect on assignment, and the type of the variable being assigned to is determinative; for variables with shared values it is therefore recommended to set the flag for all interfaces, e.g. `typeset -U PATH path'."
# — man:zshbuiltins(1)
typeset -U PATH path FPATH fpath

# zsh の “parameter” は `$～` 全般（$?, $$, $@ など）、“variable” はその中で、$foo, $PATH など alphanumeric + _ で始まるものだけ。
# Thompson shell には positional parameters しかなかったし、その後の Bourne shell などの keyword parameter（= 環境変数）も、みんなシェルスクリプトに渡される「パラメータ」を参照するもので、シェル変数も、「外から渡されなかった parameter」であり、awk の関数にローカルな（パラメータ）変数みたいなものだ。

# $PATH が colon-separated の string ならば $path は array になる。“specialな”（既定の）tied parameter
# "In cases where there are two parameters with an upper- and lowercase form of the same name, such as path and PATH, the lowercase form is an array and the uppercase form is a scalar with the elements of the array joined together by colons. These are similar to tied parameters created via ‘typeset -T’."
# — zsh: 15 Parameters https://zsh.sourceforge.io/Doc/Release/Parameters.html#Array-Parameters

# “similar to tied parameters created via ‘typeset -T’” とは言うが、
#
# ````console
# $ print ${(t)path}
# array-tied-unique-special
# $ print ${(t)PATH}
# scalar-tied-export-special
# $
# ````
#
# “tied: for parameters tied to another parameter in the manner of PATH (colon-separated list) and path (array), whether these are special parameters or user-defined with `typeset -T'”
# — man:zshexpn(1)

# `typeset -T` で tied を作る場合は名前は何でも良くて（大文字小文字とかは慣習にすぎず）、1st が scalar で 2nd が array になる
# typeset -T LD_LIBRARY_PATH ld_library_path
# ld_library_path=(/opt/foo/lib /opt/bar/lib)
# print $LD_LIBRARY_PATH   # → /opt/foo/lib:/opt/bar/lib

path=(
  "$HOME"/bin
  "$HOME"/go/bin

  # Homebrew Keg-only
  /usr/local/opt/sqlite/bin
  /usr/local/opt/mysql-client/bin
  # /usr/local/opt/postgresql@16/bin
  /opt/homebrew/bin

  /usr/local/bin
  /usr/bin
  /bin

  /usr/local/sbin
  /usr/sbin
  /sbin

  # Zsh では array items に展開される。double quote とかしてはいけない
  $path
)

is_windows() {
  [[ "$OSTYPE" == (msys|cygwin)* ]]
}

if is_windows
then
  # $LOCALAPPDATA は `C:\Users\...` の形なので、そのまま入れると、$PATH が `C:` のコロンで分割されてしまう。`/c/Users/...` の形に変換しておく
  path=("$(cygpath -u "$LOCALAPPDATA")"/Microsoft/WinGet/Links $path)
fi

# Claude Code はここに入るのだが、Node.js の方がパスで先にあると、self-update で Node.js 版の方を入れてしまうみたいだ。なので、先頭にしてみる
path=("$HOME"/.local/bin $path)

# 存在しないディレクトリを一括削除。
# "${^spec}: Turn on the RC_EXPAND_PARAM option for the evaluation of spec; if the ‘^’ is doubled, turn it off. When this option is set, array expansions of the form foo${xx}bar, where the parameter xx is set to (a b c), are substituted with ‘fooabar foobbar foocbar’ instead of the default ‘fooa b cbar’. Note that an empty array will therefore cause all arguments to be removed."
# なので、ここでは
# — [14 Expansion (zsh)](https://zsh.sourceforge.io/Doc/Release/Expansion.html#Parameter-Expansion-1)
# "Glob Qualifiers"
# "N: sets the NULL_GLOB option for the current pattern"
# "-: toggles between making the qualifiers work on symbolic links (the default) and the files they point to, if any; any symbolic link for whose target the ‘stat’ system call fails (whatever the cause of the failure) is treated as a file in its own right"
# "/: directories"
path=(${^path}(N-/))

# 普段は、親プロセスから受け継いだ時点で $PATH は export 済みなので、なくても動く。ただし、$PATH のない環境（`env -i zsh` など）から起動されると、zsh が用意する既定の $PATH は export されないので、明示しておく
export PATH

#endregion
