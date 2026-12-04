#!/usr/bin/env sh
# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_APP_ENV_CLOUDFLARE_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./app-env.sh
cd "$3" || exit; shift 3 # /shpp:sources

# Cloudflare variables that follow the application environment ($APP_ENV).
#   CLOUDFLARE_ENV: the environment in the Wrangler configuration, or empty for the top-level one
#   CF_LOCATION: "local" for the local emulator, or "remote" for Cloudflare

# Defaults, which `cf_init_env` replaces with values that follow $APP_ENV.
: "${CLOUDFLARE_ENV:=preview}"
: "${CF_LOCATION:=remote}"

# Set the Cloudflare variables that depend on $APP_ENV.
cf_init_env() {
  # System environment variables · Cloudflare Workers docs https://developers.cloudflare.com/workers/wrangler/system-environment-variables/
  case "$APP_ENV" in
    (preview)
      CLOUDFLARE_ENV=preview
      ;;
    (production|*)
      CLOUDFLARE_ENV=
      ;;
  esac
  export CLOUDFLARE_ENV

  case "$APP_ENV" in
    (test|development)
      CF_LOCATION=local
      ;;
    (*)
      CF_LOCATION=remote
      ;;
  esac
  export CF_LOCATION
}

add_app_env_hook cf_init_env
