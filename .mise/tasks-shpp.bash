#!/usr/bin/env bash
set -- __MISE_TASKS_SHPP_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" >/dev/null 2>&1 || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/cui.sh
. ../.lib/shpp.sh
popd >/dev/null || exit

: "${PSV_SHPP_TARGETS=./*.sh$CH_LF./*.bash$CH_LF}"

# [files...] SHell PreProcessor. If no filenames are provided, all files listed in $PSV_SHPP_TARGETS are processed.
task_shpp() {
  if test $# -eq 0
  then
    local disable_noglob=false
    case $- in (*f*) ;; (*) set -o noglob; disable_noglob=true;; esac
    local IFS="|"
    # shellcheck disable=SC2086
    set -- $PSV_SHPP_TARGETS
    "$disable_noglob" && set +o noglob
    unset IFS
    # shellcheck disable=SC2046
    set -- $(extglob "$@")
    if is_terminal
    then
      # echo "$@" >&2
      prompt_confirm "Process for $# files?" || return
    fi
  fi
  shpp --in-place "$@"
}
