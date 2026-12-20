#!/usr/bin/env sh
set -- _d0c5428 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

increment_var() {
  var=$((var + 1))
}

foo() {
  local var=0
  increment_var
  increment_var
  increment_var
  echo 8cacaed "$var"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (foo.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  foo "$@"
fi
