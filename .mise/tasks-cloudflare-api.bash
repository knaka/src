#!/usr/bin/env bash
set -- __MISE_TASKS_CLOUDFLARE_API_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/cloudflare-api.sh
popd >/dev/null || exit

# shellcheck disable=SC1090
test -n "${ENV_INIT_SCRIPT-}" && . "$ENV_INIT_SCRIPT"

# Verify Cloudflare API client token
task_cf__api__verify() {
  cf_api_verify
}
