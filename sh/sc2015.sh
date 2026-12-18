#!/usr/bin/env sh
set -- _a3a502f "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# 第「三」項が以下だと警告が出ない。第二項ではなく:
# * 変数代入（x=...）
# * echo / printf / exit / return などの単純なコマンド

# No warning
flag1=true
"$flag1" && foo=FOO1 || foo=FOO2
echo "$foo"

# Warned — ShellCheck: SC2015 – Note that `A && B || C` is not if-then-else. C may run when A is true. https://www.shellcheck.net/wiki/SC2015
flag2=true
"$flag2" && bar=BAR1 || { bar=BAR2; }
echo "$bar"

# Why no warning? こっちこそ警告して欲しいんだが
flag3=true
"$flag3" && { baz=BAZ1; } || baz=BAZ2
echo "$baz"

foo() { false; }

# true && a=1 || b=2          # 出ない
# true && a=1 || foo          # 出る  ← B は失敗しないのに出る
# true && foo || b=2          # 出ない ← B は失敗しうるのに出ない
# true && foo || echo x       # 出ない
# true && foo || exit 1       # 出ない
# true && foo || { b=2; }     # 出る
# true && foo || { exit 1; }  # 出る  ← 中身が exit でも、{ } で包むと出る

set -o errexit

flag4=false
qux=QUX2; "$flag4" && qux=QUX1 # これ rc!=0 になり得るので、関数末や source 先末にならないように
echo "$qux" # その後で何かすれば OK
