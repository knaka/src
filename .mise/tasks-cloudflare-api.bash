#!/usr/bin/env bash
set -- _20ec384 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/cloudflare-api.sh
popd >/dev/null || exit

# shellcheck disable=SC1090
test -n "${TASK_INIT_SCRIPT-}" && . "$TASK_INIT_SCRIPT"

# Verify Cloudflare API client token
task_cf__api__verify() {
  cf_api_verify
}
