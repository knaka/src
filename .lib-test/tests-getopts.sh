#!/usr/bin/env sh
set -- _96b57e1 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
. ../.lib/assert.sh
cd "$3" || exit; shift 3 # /shpp:sources

# Parse the arguments as a command would, and put the results in $result.
parse_args_6c1e4a7() {
  local x=false y="" config_path="" verbose=false OPTIND=1
  mut_vars_getopts xy: config-path: verbose -- "$@" || return
  shift "$((OPTIND-1))"
  result="x=$x y=$y config_path=$config_path verbose=$verbose rest=$*"
}

test_mut_getopts() {
  local result=
  # No options leave the defaults.
  parse_args_6c1e4a7 a b
  assert_eq -m 2d8f0b3 "$result" "x=false y= config_path= verbose=false rest=a b"
  # Short options: a flag, and a value given as a separate argument.
  parse_args_6c1e4a7 -x -y 1 a
  assert_eq -m 9a4c7e1 "$result" "x=true y=1 config_path= verbose=false rest=a"
  # Short options grouped, and a value attached to its option.
  parse_args_6c1e4a7 -xy2 a
  assert_eq -m 5e0b6d2 "$result" "x=true y=2 config_path= verbose=false rest=a"
  # Long options: a value after "=", and a flag.
  parse_args_6c1e4a7 --config-path=/a/b --verbose a
  assert_eq -m c3f1a8e "$result" "x=false y= config_path=/a/b verbose=true rest=a"
  # A long option value that contains "=" or is empty.
  parse_args_6c1e4a7 --config-path=k=v
  assert_eq -m 7b2e9f4 "$result" "x=false y= config_path=k=v verbose=false rest="
  parse_args_6c1e4a7 --config-path=
  assert_eq -m 1f6d3c5 "$result" "x=false y= config_path= verbose=false rest="
  # Short and long options mixed.
  parse_args_6c1e4a7 -x --config-path=/c -y 3 --verbose a b
  assert_eq -m 8e4a2b7 "$result" "x=true y=3 config_path=/c verbose=true rest=a b"
  # "--" ends the options, and the arguments after it are left as they are.
  parse_args_6c1e4a7 -x -- -y 4 --verbose
  assert_eq -m 4c9b1d6 "$result" "x=true y= config_path= verbose=false rest=-y 4 --verbose"
  # The options end at the first argument that is not an option.
  parse_args_6c1e4a7 -x a -y 5
  assert_eq -m 6a3f8e2 "$result" "x=true y= config_path= verbose=false rest=a -y 5"
  # A long option value in the next argument, followed by grouped short options.
  parse_args_6c1e4a7 --config-path /d -xy7 a
  assert_eq -m 3e7c1a5 "$result" "x=true y=7 config_path=/d verbose=false rest=a"
  # A value in the next argument is taken as it is, even if it starts with "-" or holds spaces.
  parse_args_6c1e4a7 --config-path -x a
  assert_eq -m 8b4d2f6 "$result" "x=false y= config_path=-x verbose=false rest=a"
  parse_args_6c1e4a7 --config-path "e f" a
  assert_eq -m c5a9e30 "$result" "x=false y= config_path=e f verbose=false rest=a"
  # The caller's OPTIND, kept by `local OPTIND=1` in the parser, is left unchanged.
  OPTIND=7
  parse_args_6c1e4a7 -x -y 6 a
  assert_eq -m 0d5e7a9 "$OPTIND" 7
}

# Parse the arguments with a counting option, and put the results in $result.
parse_count_args_b84f2d1() {
  local v=0 x=false OPTIND=1
  mut_vars_getopts 'xv#' -- "$@" || return
  shift "$((OPTIND-1))"
  result="v=$v x=$x rest=$*"
}

test_mut_getopts_count() {
  local result=
  # Not given, the count stays at the default.
  parse_count_args_b84f2d1 a
  assert_eq -m e1a7c30 "$result" "v=0 x=false rest=a"
  # Grouped.
  parse_count_args_b84f2d1 -vvv a
  assert_eq -m 3b8d5f2 "$result" "v=3 x=false rest=a"
  # Given separately, and grouped with another option.
  parse_count_args_b84f2d1 -v -xv -v a
  assert_eq -m 9f2c6e4 "$result" "v=3 x=true rest=a"
}

# Parse the arguments with appending options, and put the results in $result.
parse_append_args_d3a9e61() {
  local f="" include="" x=false OPTIND=1
  mut_vars_getopts 'xf+' include+ -- "$@" || return
  shift "$((OPTIND-1))"
  result="f=$f include=$include x=$x rest=$*"
}

test_mut_getopts_append() {
  local result=
  # Not given, the variable stays empty.
  parse_append_args_d3a9e61 a
  assert_eq -m 5c2f8b1 "$result" "f= include= x=false rest=a"
  # Short: values given separately, attached, and grouped with another option, each followed by the separator.
  parse_append_args_d3a9e61 -f a -fb -xf "c d" r
  assert_eq -m a7e3d90 "$result" "f=a${CH_US}b${CH_US}c d${CH_US} include= x=true rest=r"
  # Long: a value that contains "=", and an empty one.
  parse_append_args_d3a9e61 --include=p --include=q=r --include= s
  assert_eq -m 2b6f4c8 "$result" "f= include=p${CH_US}q=r${CH_US}${CH_US} x=false rest=s"
  # Long values given in the next argument, and after "=".
  parse_append_args_d3a9e61 --include p --include=q --include r s
  assert_eq -m 7d3b0e8 "$result" "f= include=p${CH_US}q${CH_US}r${CH_US} x=false rest=s"
  # Short and long options mixed, each appending to its own variable.
  parse_append_args_d3a9e61 -f 1 --include=2 -f 3
  assert_eq -m e9d1a57 "$result" "f=1${CH_US}3${CH_US} include=2${CH_US} x=false rest="
}

# Parse the arguments with an appending option, using the separator given as the first argument.
parse_append_sep_args_47c0e2b() {
  local GETOPTS_APPEND_SEPARATOR="$1"
  shift
  local include="" OPTIND=1
  mut_vars_getopts '' include+ -- "$@" || return
  result="$include"
}

test_mut_getopts_append_separator() {
  local result=
  # The caller overrides the separator with a local variable.
  parse_append_sep_args_47c0e2b , --include=a --include=b
  assert_eq -m 6f1b9d3 "$result" "a,b,"
  # The default separator is back after the caller returns.
  assert_eq -m b0e8c47 "$GETOPTS_APPEND_SEPARATOR" "$CH_US"
}

# Parse the arguments with a negatable flag, and put the results in $result.
parse_negate_args_92e5b7f() {
  local color=true verbose=false OPTIND=1
  mut_vars_getopts '' color! verbose -- "$@" || return
  shift "$((OPTIND-1))"
  result="color=$color verbose=$verbose rest=$*"
}

test_mut_getopts_negate() {
  local result=
  # Not given, the flag stays at the default.
  parse_negate_args_92e5b7f a
  assert_eq -m 4a8e1c6 "$result" "color=true verbose=false rest=a"
  # "--no-" turns the flag off.
  parse_negate_args_92e5b7f --no-color a
  assert_eq -m d2f7b93 "$result" "color=false verbose=false rest=a"
  # The last one given wins.
  parse_negate_args_92e5b7f --no-color --color a
  assert_eq -m 6c0a5e2 "$result" "color=true verbose=false rest=a"
  parse_negate_args_92e5b7f --color --no-color --verbose a
  assert_eq -m b9e3d14 "$result" "color=false verbose=true rest=a"
}
