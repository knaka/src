#!/usr/bin/env sh
# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- _BIN_ED_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Open a file in editor.

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
appdir_5d34c62="$PWD"
script_16eb3ba="$PWD"/ed.py
cd "$3" || exit; shift 3 # /shpp:sources

ed() {
  cd "$appdir_5d34c62" || return 1
  "${MISE_BIN-mise}" exec -- python ../_chdir.py "$OLDPWD" "$script_16eb3ba" "$@"
  cd "$OLDPWD" || return 1
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (ed.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  ed "$@"
fi
