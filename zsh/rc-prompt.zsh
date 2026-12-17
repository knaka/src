# ==========================================================================
#region プロンプト

# Print Project Directory. The top directory of the git, etc.
PTD=
ptd=

executed_something_f881915=false

# Enter を押下して、コマンドが実行される直前のフック関数
# $1 - 入力されたコマンドライン（そのまま）
# $2 - エイリアス展開前のコマンドライン
# $3 - エイリアス展開後のコマンドライン
preexec() {
  executed_something_f881915=true
}

is_linux() {
  test -d /proc -o -d /sys
}

if test "${TMUX_PANE+set}" = set
then
  # If -p is given, the output is printed to stdout, otherwise it is displayed in the target-client status line for up to delay milliseconds.
  TMUX_WINDOW_INDEX="$(tmux display -p "#{window_index}")"
  TMUX_WINDOW_NAME="$(tmux display -p "#{window_name}")"
fi

# Bright colors
BRED="#efcfcf"
BGREEN="#cfefcf"
BBLUE="#cfcfef"
BYELLOW="#efefcf"
BMAGENTA="#efcfef"
BCYAN="#cfefef"
GREY="#cfcfcf"

# `precmd` は、コマンドプロンプトを表示する直前に実行される
# 他の名前で登録するには、`add-zsh-hook precmd <function>` のようにする
precmd() {
  local rc=$?
  "$executed_something_f881915" || rc=0

  # black, red, green, yellow, blue, magenta, cyan and white // zsh: 18 Zsh Line Editor https://zsh.sourceforge.io/Doc/Release/Zsh-Line-Editor.html
  __prompt_fgcolor=black
  if is_windows
  then
    __prompt_fgcolor=white
  fi

  # __prompt_bgcolor=green
  __prompt_bgcolor="$GREY"
  case "$PWD" in
    (*/github.com/knaka/src(|/*)|"$HOME"/src(|/*))
      __prompt_bgcolor="$BBLUE"
      ;;
    ("$HOME"/MyDrive/doc(|/*)|"$HOME"/doc(|/*))
      __prompt_bgcolor="$BYELLOW"
      ;;
    (*/github.com/knaka/ayutayaweb(|/*))
      __prompt_bgcolor="$BGREEN"
      ;;
    (*/github.com/knaka/ayutayasvc(|/*))
      __prompt_bgcolor="$BMAGENTA"
      ;;
  esac
  tab_bg_r=$((16#${__prompt_bgcolor:1:2}))
  tab_bg_g=$((16#${__prompt_bgcolor:3:2}))
  tab_bg_b=$((16#${__prompt_bgcolor:5:2}))

  if is_linux
  then
    __prompt_bgcolor=cyan
  fi
  __prompt_bold="%b"
  if test "$rc" != 0
  then
    __prompt_fgcolor=white
    __prompt_bgcolor=red
    if is_linux
    then
      __prompt_bgcolor=magenta
    fi
    __prompt_bold="%B"
  fi

  local main_str="-"
  if test "${WINDOW+set}" = set
  then
    main_str="$WINDOW"
  elif test "${TMUX_WINDOW_INDEX+set}" = set
  then
    main_str="${TMUX_WINDOW_INDEX}"
  fi

  local pwd_str="${PWD/$HOME/~}"

  # If remote, prepend hostname
  if test "${SSH_CONNECTION+set}" = set
  then
    pwd_str="$(hostname):$pwd_str"
  fi

  # main_str="$main_str $pwd_str"
  main_str="$pwd_str"

  local right_str=
  local delim=
  local title="$pwd_str"

  local git_branches
  git_branches="$(command git branch 2>/dev/null)" || :
  if test -n "$git_branches"
  then
    # Project Top Directory
    # PTD="$(git rev-parse --show-toplevel 2>/dev/null)" || :
    PTD="$(cd "$(command git rev-parse --show-cdup 2>/dev/null)"; echo "$PWD")"
    ptd="$PTD"
    local rel_path="${PWD#$PTD}"
    local git_branch
    git_branch="$(echo "$git_branches" | sed -n -e 's/^* *//p')"
    right_str="${delim}${right_str} $git_branch"
    delim=" "
    title="git:${PTD##*/}""$rel_path"
  fi

  # * main, stat を確立させます
  # * 右マージン (margin) 確定
  #   * 必要行数 required_line_num = (#main / width) + 1
  #   * 必要桁数 required_column_num = required_line_num * width
  #   * rmargin = required_column_num - #main
  # * 埋め草 padding_num
  #   * rmargin += width while rmargin < #stat
  #   * padding_num = rmargin - #stat
  # * 出力
  #   * main + padding_num . ' ' + $stat + プロンプト

  local line_num=$(((${#main_str} / COLUMNS) + 1))
  local column_num=$((line_num * COLUMNS))
  local rmargin_num=$((column_num - ${#main_str}))
  while test $rmargin_num -lt $((${#right_str} + 1))
  do
    rmargin_num=$((rmargin_num + COLUMNS))
  done
  local padding_num=$((rmargin_num - ${#right_str}))

  __prompt_str="${main_str}$(printf "%0.s " {1..${padding_num}})${right_str}"

  export TERMINAL_TITLE="$title"
  printf "\033]0;%s\007" "$title"
  if test -n "$tab_bg_r"
  then
    printf "\033]6;1;bg;red;brightness;%s\a" "$tab_bg_r"
    printf "\033]6;1;bg;green;brightness;%s\a" "$tab_bg_g"
    printf "\033]6;1;bg;blue;brightness;%s\a" "$tab_bg_b"
  fi

  # case "$TERM" in
  #   (xterm*)
  #     print -Pn "\e]0;%n@%m: %~\a"
  #     ;;
  #   (screen*)
  #     print -Pn "???"
  #     ;;
  # esac
}

# zsh: 13 Prompt Expansion https://zsh.sourceforge.io/Doc/Release/Prompt-Expansion.html
setopt promptsubst
# PS1='%K{${prompt_bgcolor}}$leftstr${(l,COLUMNS-${#${(%)centerstr}},)${${:-$rightstr}//[%]/%%}}%k$ '
# PS1='%K{${prompt_bgcolor}}$leftstr $centerstr $rightstr%k$ '
#ツメツメ行でのプロンプト
#PS1='%F{black}%K{${prompt_bgcolor}}$main_str $right_str%k%f$ '

# zsh: 13 Prompt Expansion https://zsh.sourceforge.io/Doc/Release/Prompt-Expansion.html
#   %F, %f: Foreground color
#   %K, %k: Background color
#   %B, %b: prompt_bold
PS1='%F{${__prompt_fgcolor}}%K{${__prompt_bgcolor}}$__prompt_bold$__prompt_str%b%k%f'$'\n''$ '

#endregion
