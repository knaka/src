# ==========================================================================
#region Key Bindings

# 注意: zle の選択範囲 (region) について書くコメントは、行頭を「region」にせず「リージョン」と書く。VS Code は、`#` の後に空白があっても `#region` と同じ開始マーカーとみなす（`^\s*#\s*#?region\b`）ので、下の `#endregion` がそちらと組になり、この region が折りたためなくなる

# MacのVimでCtrl + sとCtrl + qのキーマップ割り当てが効かない問題 - Qiita https://qiita.com/minamijoyo/items/727e97956a118bae1a99
stty stop undef
stty start undef

# man:zshzle(1): Zsh command Line Editor - Linux man page https://linux.die.net/man/1/zshzle

# EOF で抜けないように。
setopt ignore_eof

# zshのzstyleでの補完時の挙動について - voidy21の日記 https://voidy21.hatenablog.jp/entry/20090902/1251918174

# 補完キー連打で順に補完候補をローテートで補完
unsetopt auto_menu

# コマンドラインの引数で --prefix=/usr などの = 以降でも補完できる
setopt magic_equal_subst

# Emacs モードだと ^x がマルチストロークの 1 キー目になってしまうので、vi モードにする（これ、何とか Emacs モードから ^x～ だけ削除できないものか）
# bindkey -v

# To use C-s
# stty コマンド - IBM Documentation https://www.ibm.com/docs/ja/aix/7.1?topic=s-stty-command
stty -ixon

# 以下、ターミナル上でシーケンスして拾えないキーアサインは、Karabiner Elements で F13～ のファンクションキーに割り当て、そこへ bind する。今は F13～F18 が使われている。

# Comprehensive keyboard handling in terminals - kitty https://sw.kovidgoyal.net/kitty/keyboard-protocol
# zle-line-init()   { print -n '\e[>1u' }   # 行編集開始時に有効化
# zle-line-finish() { print -n '\e[<u' }    # コマンド実行前に解除
# zle -N zle-line-init
# zle -N zle-line-finish

# ターミナルが右 Option + . で Esc + . を送出している必要がある
bindkey '^[.' insert-last-word

function delete-region() {
  zle kill-region
  CUTBUFFER=$killring[1]
  shift killring
}
# "-N widget [ function ]" で、New Widget の意味。関数を `-N` してはじめて widget として使えるらしい // man:zshzle(1): zsh editor - Linux man page https://linux.die.net/man/1/zshzle
zle -N delete-region

function backward-delete-char-or-region() {
  # [18 Zsh Line Editor (zsh)](https://zsh.sourceforge.io/Doc/Release/Zsh-Line-Editor.html)
  # REGION_ACTIVE (integer) : Indicates if the region is currently active. It can be assigned 0 or 1 to deactivate and activate the region respectively. 
  if ((REGION_ACTIVE))
  then
    zle delete-region
  else
    zle backward-delete-char
  fi
}
zle -N backward-delete-char-or-region

bindkey '^h' backward-delete-char-or-region

# リージョンがあればそれを削除（killring には残さない）。無ければ通常どおり、カーソル位置の 1 文字を削除する
function delete-char-or-region() {
  if ((REGION_ACTIVE))
  then
    zle delete-region
  else
    zle delete-char
  fi
}
zle -N delete-char-or-region

bindkey '^g' delete-char-or-region

# 元ネタ // shell - Zsh zle shift selection - Stack Overflow https://stackoverflow.com/questions/5407916/zsh-zle-shift-selection

# Shift + カーソル移動で、必要ならばマークを開始しつつ region を拡縮する
shift-move() {
  ((REGION_ACTIVE)) || zle set-mark-command
  zle "$1"
}

# Shift + カーソル移動に key を bind
for key              seq         widget (
    shift-left       $'\e[1;2D'  backward-char
    shift-right      $'\e[1;2C'  forward-char
    shift-alt-left   $'\e[1;4D'  backward-word
    shift-alt-right  $'\e[1;4C'  forward-word
    f13              $'\e[1;2P'  beginning-of-line
    f14              $'\e[1;2Q'  end-of-line
) {
  functions[shift-$key]="shift-move $widget"
  zle -N shift-"$key"
  bindkey "$seq" shift-"$key"
}

# カーソル移動でリージョン選択を解除するラッパー
unmark-move() {
  ((REGION_ACTIVE)) && zle deactivate-region
  zle $1
}

# リージョン解除しつつカーソル移動に key を bind
for key        seq      widget (
    left       $'\e[D'  backward-char
    # right      $'\e[C'  forward-char
    right      '^d'     forward-char
    opt-left   $'\eb'   backward-word
    opt-right  $'\ef'   forward-word
    # iTerm2 上での Cmd + left, right は ^A, ^E を発行する
    cmd-left   '^a'     beginning-of-line
    cmd-right  '^e'     end-of-line
    # up-line-or-history
    # down-line-or-history
) {
  functions[unmark-$widget]="unmark-move $widget"
  zle -N unmark-"$widget"
  bindkey "$seq" unmark-"$widget"
}

cutbuffer-to-clipboard() {
  # -r: Ignore the escape conventions of echo.
  # -n: Do not add a newline to the output.
  # `--` は options 終わりの意味で、`$CUTBUFFER` が `-` で始まっても良いように。
  print -rn -- "$CUTBUFFER" \
  | if command -v pbcopy >/dev/null 2>&1
    then
      pbcopy
    else
      sc
    fi
}

# リージョンを killring とクリップボードへ送って削除
x-kill-region() {
  ((REGION_ACTIVE)) || return 0
  zle kill-region
  cutbuffer-to-clipboard
}
zle -N x-kill-region

# F16: カット
bindkey '\e[1;2S' x-kill-region

# リージョンを、killring とクリップボードへ送る
x-copy-region-as-kill() {
  ((REGION_ACTIVE)) || return 0
  # zsh: 18 Zsh Line Editor https://zsh.sourceforge.io/Doc/Release/Zsh-Line-Editor.html
  zle copy-region-as-kill
  cutbuffer-to-clipboard
}
zle -N x-copy-region-as-kill

# F17: コピー
bindkey '\e[15;2~' x-copy-region-as-kill

# 全選択
select-all() {
  # zle beginning-of-line
  # あれ？ 複数行一括選択、以前はできていたと思うんだが
  # zle beginning-of-buffer-or-history
  CURSOR=0
  zle set-mark-command
  # zle end-of-line
  CURSOR=$#BUFFER
  # zle end-of-buffer-or-history
}
zle -N select-all

# # F15: 全選択
# bindkey '\e[1;2R' select-all

# macos - How to expand aliases inline in zsh? - Super User https://superuser.com/questions/1514569/how-to-expand-aliases-inline-in-zsh
# *エイリアスをコマンドライン上の補完で展開することもできる
# できるんだが、これなら alias の command substitution 展開した方が良いかも？ そうすれば、peco 等の選択結果がヒストリに残るのだ（グローバルエイリアスだと、ヒストリに残るのはエイリアス）。` をもっと打ちやすいところへ移動させて`
# やり方としては、下記二種類が考えられる
#   * command substitution で置換する
#   * 何らかのショートカットで widget を起動して ZLE で挿入する
# 後者が素直で効率的だが、キーが限られる？ いやそもそも、peco 併用でいろいろ起動するショートカットを作ればいいのか

# autoload -Uz compinit; compinit;
# bindkey "^k" _expand_alias
# zstyle ':completion:*' completer _expand_alias _complete _ignored
# zstyle ':completion:*' regular true

# zstyle ':completion:*' fake-files /c:/c /d:/d /e:/e
# compdef -d c:
# compdef -d C:

#endregion
