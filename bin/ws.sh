#!/usr/bin/env sh
set -- _b25e660 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Open workspace.

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ./ed.sh
cd "$3" || exit; shift 3 # /shpp:sources

ws() {
  ed --dir "$@"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (ws.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  ws "$@"
fi
