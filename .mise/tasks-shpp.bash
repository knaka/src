#!/usr/bin/env bash
set -- __MISE_TASKS_SHPP_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" >/dev/null 2>&1 || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/cui.sh
. ../.lib/shpp.sh
popd >/dev/null || exit

: "${LSV_SHPP_TARGETS=./*.sh$CH_LF./*.bash$CH_LF}"

# [files...] SHell PreProcessor. If no filenames are provided, all files listed in $LSV_SHPP_TARGETS are processed.
task_shpp() {
  if test $# -eq 0
  then
    local IFS
    local disable_noglob=false
    case $- in (*f*) ;; (*) set -o noglob; disable_noglob=true;; esac
    IFS="$CH_LF"
    # shellcheck disable=SC2086
    set -- $LSV_SHPP_TARGETS
    "$disable_noglob" && set +o noglob
    # shellcheck disable=SC2046
    set -- $(extglob "$@")
    unset IFS
    if is_terminal
    then
      # echo "$@" >&2
      prompt_confirm "Process for $# files?" || return
    fi
  fi
  shpp --in-place "$@"
}
