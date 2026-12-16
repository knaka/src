#!/usr/bin/env sh
set -- _877da12 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

e_direct() {
  mise exec -- "$@"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (e.direct.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  e_direct "$@"
fi
