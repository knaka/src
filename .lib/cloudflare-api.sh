#!/usr/bin/env sh
set -- __LIB_CLOUDFLARE_API_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Refer to the following page for instructions on how to get the API token.
# — [Create API token · Cloudflare Fundamentals docs](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/)
#
# Instructions on Cloudflare dashboard:
#   - Dashboard -> Menu -> "Profile" -> "API Tokens" -> Press "Create Token"
#   - Use the "Edit zone DNS" template

cf_req() {
  if test "${CF_API_TOKEN+set}" != set || test -z "$CF_API_TOKEN"
  then
    echo "Cloudflare API token \$CF_API_TOKEN is not set." >&2
    return 1
  fi
  local method="$1"
  shift
  local url="$1"
  shift
  local body=""
  if test "${1+set}" = set
  then
    body="$1"
    shift
  fi
  set -- \
    --request "$method" \
    "$url" \
    --data "$body" \
    --fail \
    --header "Authorization: Bearer $CF_API_TOKEN" \
    --header "Content-Type: application/json" \
    --silent \
    "$@"
  curl "$@" | jq .
}

cf_api_verify() {
  cf_req GET "https://api.cloudflare.com/client/v4/user/tokens/verify"
}
