#!/usr/bin/env sh
set -- __INIT_ENV_PG_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ./.lib "$OLDPWD" "$@" # shpp:sources
. ./.lib/utils.sh
. ./.lib/app-env.sh
. ./.lib/env-var.sh
cd "$3" || exit; shift 3 # /shpp:sources

# The connection variables as they were before any hook changed them.
for name_f401256 in PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE DATABASE_URL
do
  save_env "$name_f401256"
done
unset name_f401256

init_pg_f401256() {
  case "$APP_ENV" in
    # In Mise daemon processes, $MISE_ENV is "production".
    (postgres|production)
      restore_env PGHOST
      restore_env PGPORT
      restore_env PGUSER
      restore_env PGPASSWORD
      restore_env PGDATABASE
      restore_env DATABASE_URL
      ;;
    (development)
      restore_env PGHOST
      restore_env PGPORT
      restore_env PGUSER
      restore_env PGPASSWORD
      PGDATABASE="${APP_ENV}"
      export PGDATABASE
      restore_env DATABASE_URL
      ;;
    (*)
      # Unsetting them would make clients connect to the default ("postgres") database.
      PGHOST=
      PGPORT=
      PGUSER=
      PGPASSWORD=
      PGDATABASE=
      DATABASE_URL=
      export PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE DATABASE_URL
      ;;
  esac
}

add_app_env_hook init_pg_f401256
