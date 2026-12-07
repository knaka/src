#!/usr/bin/env bash
set -- __LIB_TEST_TESTS_MISE_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/assert.sh
. ../.lib/invocation.sh
popd >/dev/null || exit

test_mise_params() {
  echo "INVOCATION_ID:" "$INVOCATION_ID"
  assert_match '^[[:digit:]]+-[[:digit:]]+$' "$INVOCATION_ID"
  local dir
  dir="$(invocation_dir_path)"
  echo "invocation_dir_path:" "$dir"
  # The PID followed by the start time from procstart(1), which mise installs as a tool.
  assert_match '/invocation-[[:digit:]]+-[[:digit:]]+$' "$dir"
}
