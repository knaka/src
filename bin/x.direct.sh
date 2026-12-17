#!/usr/bin/env sh
set -- _877da12 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

x_direct() {
  mise x -- "$@"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (x.direct.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  x_direct "$@"
fi
