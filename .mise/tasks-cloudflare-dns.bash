#!/usr/bin/env bash
set -- __MISE_TASKS_CLOUDFLARE_DNS_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/memoize.sh
. ../.lib/cloudflare-api-dns.sh
popd >/dev/null || exit

# shellcheck disable=SC1090
test -n "${ENV_INIT_SCRIPT-}" && . "$ENV_INIT_SCRIPT"

# Get Cloudflare DNS zone information
task_cf__dns__zone() {
  cf_zone "$DNS_ZONE_NAME"
}

# Get Cloudflare DNS zone ID
task_cf__dns__zone__id() {
  cf_zone_id "$DNS_ZONE_NAME"
}

# List all Cloudflare DNS records for the zone
task_cf__dns__records() {
  cf_dns_records "$DNS_ZONE_NAME"
}
