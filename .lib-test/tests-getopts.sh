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
