#!/usr/bin/env bash
set -- _c8e415d "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
popd >/dev/null || exit

launch_delta() {
  # [delta | mise versions](https://mise-versions.jdx.dev/tools/delta)
  "$MISE_BIN" exec "delta@latest" -- delta "$@"
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 launch_delta "$@"
fi
