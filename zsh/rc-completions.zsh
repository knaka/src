# 補完

# [9 Functions (zsh)](https://zsh.sourceforge.io/Doc/Release/Functions.html)
# zshの補完 - Qiita https://qiita.com/minnsou/items/3e9f200f9f2cc9a92920
# 自作補完スクリプトのパス // Zsh: 自作コマンドで補完できるようにする https://zenn.dev/noraworld/articles/self-made-command-zsh-completion
# FPATH="$HOME/swh/zsh/site-functions:$FPATH"

# site-functions: Homebrew の各パッケージに付属する補完
# zsh-completions: 補完が付属しないコマンドのための補完集
fpath=(
  # "N: sets the NULL_GLOB option for the current pattern"
  # — zsh: 14 Expansion https://zsh.sourceforge.io/Doc/Release/Expansion.htmle-Qualifiers
  # (N-/) は glob 修飾子 (Glob Qualifiers)。ディレクトリが存在するときだけ要素として残す
  #   N: 一致するものがなければ、エラーにせず空に展開する (NULL_GLOB)
  #   -: シンボリックリンクは、リンク先で判定する
  #   /: ディレクトリのみ

  # macOS (Apple Silicon) の Homebrew
  /opt/homebrew/share/zsh/site-functions(N-/)
  /opt/homebrew/share/zsh-completions(N-/)

  # Linux の Homebrew
  /home/linuxbrew/.linuxbrew/share/zsh/site-functions(N-/)
  /home/linuxbrew/.linuxbrew/share/zsh-completions(N-/)

  # Windows の MSYS2。`mingw-w64-ucrt-x86_64-ripgrep` などの、環境ごとのパッケージに付属する補完
  /{ucrt64,clang64,clangarm64,mingw64}/share/zsh/site-functions(N-/)

  $fpath

  # Linux のディストリビューションのパッケージに付属する補完。ディストリビューション付属の zsh なら、たいてい既定の $fpath に入っている。Homebrew の zsh など、別の zsh を使うときのために加えておく
  #   site-functions: Arch, Fedora など
  #   vendor-completions: Debian, Ubuntu
  /usr/share/zsh/site-functions(N-/)
  /usr/share/zsh/vendor-completions(N-/)
)

# 以下は、macOS 付属の /bin/zsh のバイナリに埋め込まれている、$fpath の既定値（`zsh -fc 'print -l $fpath'` で確認できる）:
#   /usr/share/zsh/site-functions: zsh 本体以外の、OS 側で追加する関数の置き場所。macOS では空
#   /usr/share/zsh/*.*/functions: zsh 本体に付属する関数。compinit, add-zsh-hook, vcs_info や、標準の補完（_git, _ssh など）。*.* は zsh のバージョン
#   /usr/local/share/zsh/site-functions: ユーザーが /usr/local に入れたソフトウェアの補完など。Intel Mac の Homebrew は prefix が /usr/local なので、ここを使う。Apple Silicon の Homebrew は /opt/homebrew なので、上で自分で追加する必要がある

# macでzshでzsh compinit: insecure directoriesの警告が出る問題 - Qiita https://qiita.com/ayihis@github/items/88f627b2566d6341a741
# zshで適度なcase-insensitive補完 - Qiita https://qiita.com/watertight/items/2454f3e9e43ef647eb6b

# コマンドごとの補完（`git` のサブコマンドやオプションなど）を有効にする。zsh の既定では無効で、これがないと、ファイル名やコマンド名などの基本的な補完しか効かない
# compinit は $fpath 中の `_git` などの補完関数を探してコマンドに対応付け、補完用の widget を新しい補完システムのものに置き換える。`compdef` もここで定義される
# compinit 自体も $fpath 中のファイルにある関数なので、まず autoload で読み込めるようにしてから呼び出す
# — man:zshcompsys(1)#Use_of_compinit
#
# autoload については man:zshbuiltins(1) 参照
# -U: 読み込み時にエイリアス展開をしない
# -z: KSH_AUTOLOAD の設定によらず zsh 形式で読み込む
# compinit は、$FPATH を更新してから呼び出す
# ここでの `compinit` はファイル名であり、zsh だと fpath 上のファイル名は同時に関数名になり、ファイル内容が関数定義になる。つまり /usr/share/zsh/*.*/functions/compinit
# ````console
# $ whence -v compinit
# compinit is an autoload shell function from /usr/share/zsh/5.9/functions/compinit
# $
# ````
autoload -Uz compinit && compinit

# mise の補完。mise は Homebrew で入れたものではなく、補完ファイルが $fpath に置かれないので、自分で読み込む
if command -v mise >/dev/null
then
  eval "$(mise completion zsh)"
  # 上の eval で `mise` 用に登録された、本来の補完関数の名前（今は `_mise`）。下で上書きする前に控えておく。名前は mise の内部の都合で変わりうるので、直接は書かない
  #   $_comps: コマンド名から補完関数の名前を引く連想配列。compdef で登録すると、ここに入る
  _mise_orig_compfunc=${_comps[mise]:-_default}
  # `mise exec ... -- cmd` の `--` より後ろは、cmd 自身の補完に任せる。mise の補完だけだと、cmd の引数はファイル名としてしか補完されない
  # `time` などの補完（$fpath 中の `_precommand`）と同じ方法
  _mise_exec_aware() {
    # $words と $CURRENT は、補完の実行中だけ存在する特別な変数。書き換えると、この先で呼ぶ補完関数からもそう見える
    #   $words: コマンドラインの単語の配列。`mise exec -- go bui` なら (mise exec -- go bui)
    #   $CURRENT: カーソルのある単語の番号（1 から始まる）。上の例では 5
    # — man:zshcompwid(1)#COMPLETION_SPECIAL_PARAMETERS
    if [[ "${words[2]-}" == (exec|x) ]]
    then
      # `--` の位置。なければ、要素数 + 1 になる
      local -i i=${words[(i)--]}
      if ((i < CURRENT))
      then
        # `--` までを取り除き、残りを普通のコマンドラインとして補完する
        shift $i words
        ((CURRENT -= i))
        # 書き換えた $words と $CURRENT をもとに、補完をやり直す。コマンド名の位置ならコマンド名を、引数の位置ならそのコマンド用の補完関数を探して補完する
        # -p: 前置きのコマンド（precommand）を伝える。$words からはもう `mise exec --` が取り除かれていて、直接入力されたコマンドと区別がつかないので、別に伝える必要がある
        #   mise から実行できるのは外部コマンドだけなので、これにより、コマンド名の候補から zsh の builtin や関数が除かれる
        #   `mise` という名前自体に意味はなく、`time` や `noglob` などの、zsh 自身が処理する precommand でなければ、何でも同じ結果になる
        # — man:zshcompsys(1) の `_normal`
        _normal -p mise
        return
      fi
    fi
    # それ以外は、上の eval で定義された、mise 本来の補完関数に任せる
    # mise の補完関数は、$words ではなく $BUFFER（入力中の行全体）の、$CURSOR より前を読む。`time mise run ...` のように前置きのコマンドがあると解釈できないので、この関数の中でだけ `mise ...` から入力されているように見せる
    # -h: 同名の特別な変数を隠して、普通のローカル変数を作る。実際の入力行は変わらない
    # $PREFIX は、カーソルのある単語の、カーソルより前の部分
    local -h BUFFER="${(j: :)words[1,CURRENT-1]} $PREFIX"
    local -h CURSOR=${#BUFFER}
    "$_mise_orig_compfunc" "$@"
  }
  # `compdef 関数 コマンド` で、コマンドの補完に使う関数を登録する。上の eval の中で mise 本来の補完関数が登録済みなので、それを上書きする。eval より後に書くこと
  # — man:zshcompsys(1)
  compdef _mise_exec_aware mise mise.cmd

  if command -v x >/dev/null
  then
    # `x ...` で mise exec 相当
    _x_as_precommand() {
      shift words
      ((CURRENT -= 1))
      _normal -p x
      return
    }
    compdef _x_as_precommand x
  fi

  if command -v t >/dev/null
  then
    # `t ...` を `mise run ...` とみなして、タスク名などを補完する
    _t_as_mise_run() {
      # 先頭の `t` を `mise run` に置き換えて、補完をやり直す。`mise` に登録された補完関数（上の _mise_exec_aware）が呼ばれる
      # (@): double quote の中でも配列の要素を分けたままにする。空の要素（`t foo ""` など）も消えない
      words=(mise run "${(@)words[2,-1]}")
      ((CURRENT += 1))
      _normal
    }
    compdef _t_as_mise_run t
  fi

fi

# Completion for Windows drive letter directories.
if is_windows
then
  # zsh completion issue · Issue #38 · msys2/MSYS2-packages https://github.com/msys2/MSYS2-packages/issues/38
  () {
    local drives=$(mount | sed -rn 's#^[A-Z]: on /([a-z]).*#\1#p' | tr '\n' ' ')
    zstyle ':completion:*' fake-files /: "/:$drives"
  }
fi
