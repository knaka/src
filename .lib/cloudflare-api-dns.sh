#!/usr/bin/env sh
set -- __LIB_CLOUDFLARE_API_DNS_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
  init_temp_dir
. ./memoize.sh
. ./cloudflare-api.sh
cd "$3" || exit; shift 3 # /shpp:sources

cf_zones() {
  local resp="$TEMP_DIR"/f84002f.json
  cf_req GET "https://api.cloudflare.com/client/v4/zones" >"$resp"
  if ! jq --exit-status 'if .success then .result else empty end' <"$resp"
  then
    jq . <"$resp" >&2
    return 1
  fi
}

cf_zone() {
  local zone_name="$1"
  memoize cf_zones \
  | jq --exit-status \
      --arg zone_name "$zone_name" \
      '.[] | select(.name == $zone_name)'
}

cf_zone_id() {
  cf_zone "$1" | jq --exit-status --raw-output '.id'
}

cf_dns_records() {
  local zone_name="$1"
  local zone_id
  zone_id="$(cf_zone_id "$zone_name")"
  local resp="$TEMP_DIR"/fc848cf.json
  cf_req GET "https://api.cloudflare.com/client/v4/zones/$zone_id/dns_records" >"$resp"
  if ! jq --exit-status 'if .success then .result else empty end' <"$resp"
  then
    jq . <"$resp" >&2
    return 1
  fi
}

cf_dns_record() {
  local zone_name="$1"
  local record_name="$2"
  local record_type="$3"
  cf_dns_records "$zone_name" \
  | jq --exit-status \
      --arg record_name "$record_name" \
      --arg record_type "$record_type" \
      '.[] | select(.name == $record_name and .type == $record_type)'
}

cf_a_record_ensure() {
  local zone_name="$1"
  local record_name="$2"
  local ip_address="$3"
  local zone_id
  zone_id="$(cf_zone_id "$zone_name")"
  local method="POST"
  local url="https://api.cloudflare.com/client/v4/zones/$zone_id/dns_records"
  local body
  body="$(
    # TTL: 1 for automatic
    jq --null-input --compact-output \
      --arg record_type "A" \
      --arg record_name "$record_name" \
      --arg ip_address "$ip_address" \
      '{
        type: $record_type,
        name: $record_name,
        content: $ip_address,
        ttl: 1,
        proxied: false
      }'
  )"
  local dns_record
  if dns_record="$(cf_dns_record "$zone_name" "$record_name" "A")"
  then
    # Update existing record
    local dns_record_id
    dns_record_id="$(echo "$dns_record" | jq --raw-output '.id')"
    url="https://api.cloudflare.com/client/v4/zones/$zone_id/dns_records/$dns_record_id"
    method="PUT"
  fi
  cf_req "$method" "$url" "$body" | jq .
}
