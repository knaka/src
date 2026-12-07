#!/usr/bin/env bash
set -- __LIB_TEST_TESTS_MISE_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/assert.sh
popd >/dev/null || exit

test_mise_params() {
  echo "INVOCATION_PID:" "$INVOCATION_PID"
  assert_match '^[[:digit:]]+$' "$INVOCATION_PID"
  echo "INVOCATION_ID:" "$INVOCATION_ID"
  assert_match '^[[:digit:]]+-[[:digit:]]+$' "$INVOCATION_ID"
  if is_windows
  then
    # cksum(1) of empty input: the line for the mise process was not found in `ps --windows`.
    assert_neq -m "no line for the mise process in ps --windows" 4294967295 "${INVOCATION_ID#*-}"
  fi
}
