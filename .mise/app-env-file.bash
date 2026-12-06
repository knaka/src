pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/app-env-file.sh
popd >/dev/null || exit

case "$APP_ENV" in
  (postgres)
    # Keep the admin user's credential variables that the postgres daemon sets.
    ;;
  (development)
    export PGDATABASE="$APP_ENV"
    ;;
  (*)
    # Unsetting them would make clients connect to the default ("postgres") database.
    export PGHOST=""
    export PGPORT=""
    export PGUSER=""
    export PGPASSWORD=""
    export PGDATABASE=""
    export DATABASE_URL=""
    ;;
esac
