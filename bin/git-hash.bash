#!/usr/bin/env bash
set -- _BIN_GIT_HASH_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
popd >/dev/null || exit

git_hash() {
  local short_opt="--short"
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (long) short_opt=;;
      (short) short_opt="--short";;
      (?) return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  if test $# -eq 0
  then
    printf "HEAD "
    git rev-parse ${short_opt:+"$short_opt"} HEAD
  else
    local item
    for item in "$@"
    do
      ! test -e "$item" && echo "Not found: $item" && return 1
      printf "%s " "$item"
      git rev-parse ${short_opt:+"$short_opt"} HEAD:./"$(abs2rel "$(realpath "$item")")"
    done
  fi
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 git_hash "$@"
fi
