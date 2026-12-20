#!/usr/bin/env bash
set -- __MISE_TASKS_DOCKER_PG_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

#MISE_ALL env.MISE_BIN = "{{ mise_bin }}"

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/ip.sh
popd >/dev/null || exit

# ==========================================================================
#region PostgreSQL in Docker

# These tasks run PostgreSQL in a Docker container. They require:
#   - The docker:ref and docker:unref tasks.
#   - The psql and psqldef commands, for the db:local:cli2 and db:local:migrate tasks.
# The superuser and the database are taken from $PGUSER, $PGPASSWORD and $PGDATABASE.

# postgres Tags | Docker Hub https://hub.docker.com/_/postgres/tags
: "${PG_CONTAINER_IMAGE:=postgres:18.4}"
# The name of the container. It must be unique on the host, so the default includes the project directory name.
: "${PG_CONTAINER_NAME:="$(printf "postgres-%s" "$(realpath "$PROJECT_DIR" | sha256 | sed -Ee 's/^(.......).*/\1/')")"}"

# The host directory that keeps the data of the database cluster.
: "${PG_DATA_DIR:=$PROJECT_DIR/pgdata}"
: "${PG_INITDB_ARGS:=--auth=md5 --no-locale --encoding=UTF8}"

export PGHOST=127.0.0.1

# The data directory in the container. The image of PostgreSQL 18 or later uses /var/lib/postgresql/<major version>/docker.
pg_container_data_dir() {
  local tag="${PG_CONTAINER_IMAGE##*:}"
  echo "/var/lib/postgresql/${tag%%.*}/docker"
}

# Print the ID of the container, if it exists. With --running, only if it is running.
pg_container_id() {
  if test "${1-}" = --running
  then
    set -- --filter status=running
  else
    set -- --all
  fi
  docker ps --quiet --filter "name=^${PG_CONTAINER_NAME}\$" "$@"
}

# Print the host port to which the port 5432 of the PostgreSQL container is published.
pg_host_port() {
  local address
  address="$(docker port "$PG_CONTAINER_NAME" 5432/tcp | head -n 1)" || return 1
  test -n "$address" || return 1
  echo "${address##*:}"
}

container_name_8c61c63() {
  local hash
  hash="$(realpath "$PROJECT_DIR" | sha256 | sed -Ee 's/^(.......).*/\1/')"
  printf "postgres-%s\n" "$hash"
}

task_docker__pg__name() {
  container_name_8c61c63
}

task_docker__pg__address() {
  docker port "$PG_CONTAINER_NAME" 5432/tcp
}

task_docker__pg__host() {
  task_docker__pg__address | sed -Ee 's/:.*//'
}

task_docker__pg__port() {
  task_docker__pg__address | sed -Ee 's/.*://'
}

# Start database service.
#MISE depends = ["docker:ref"]
task_docker__pg__start() {
  local local_port=
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (port) local_port="$OPTARG";;
      ('?') return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  if test -n "$(pg_container_id --running 2>/dev/null)"
  then
    echo "Database service is already running." >&2
    return 0
  fi
  # A stopped container keeps the port it was created with. Recreate it; the data is kept in $PG_DATA_DIR.
  if test -n "$(pg_container_id)"
  then
    docker rm "$PG_CONTAINER_NAME" >/dev/null
  fi
  if test -z "$local_port"
  then
    local_port="$(ip_random_free_port)"
  fi
  mkdir -p "$PG_DATA_DIR"
  echo "Starting database service ..." >&2
  docker run --detach \
    --name "$PG_CONTAINER_NAME" \
    --publish "127.0.0.1:$local_port:5432" \
    --volume "$PG_DATA_DIR:$(pg_container_data_dir)" \
    --env POSTGRES_USER="$PGUSER" \
    --env POSTGRES_PASSWORD="$PGPASSWORD" \
    --env POSTGRES_INITDB_ARGS="$PG_INITDB_ARGS" \
    "$PG_CONTAINER_IMAGE" \
    >/dev/null
  # Wait until the server accepts connections. The first start takes longer, as it initializes the database cluster.
  local i
  for ((i = 0; i < 60; i++))
  do
    if docker exec "$PG_CONTAINER_NAME" pg_isready --quiet --host=127.0.0.1 --username="$PGUSER"
    then
      echo "Done." >&2
      return 0
    fi
    if test -z "$(pg_container_id --running)"
    then
      echo "Database service has exited." >&2
      docker logs --tail 20 "$PG_CONTAINER_NAME" >&2
      return 1
    fi
    sleep 1
  done
  echo "Timed out waiting for database service to start." >&2
  return 1
}

# Stop database service.
task_docker__pg__stop() {
  if test -z "$(pg_container_id)"
  then
    echo "Database service is not running." >&2
    return 0
  fi
  docker stop "$PG_CONTAINER_NAME" >/dev/null
  docker rm "$PG_CONTAINER_NAME" >/dev/null
}

# Show database service status.
task_docker__pg__status() {
  if test -z "$(pg_container_id --running)"
  then
    echo "Database service is not running." >&2
    return 1
  fi
  docker ps --filter "name=^${PG_CONTAINER_NAME}\$"
}

# Run a command in the container, with a TTY if both stdin and stdout are terminals.
docker_exec_auto_tty() {
  if is_terminal
  then
    set -- --tty "$@"
  fi
  docker exec --interactive "$@"
}

# Create database.
#MISE depends = ["docker:ref", "docker:pg:start"]
#MISE depends_post = ["docker:unref"]
task_docker__pg__create() {
  docker_exec_auto_tty \
    --env PGPASSWORD="$PGPASSWORD" \
    --env PGUSER="$PGUSER" \
    --env PGDATABASE=postgres \
    "$PG_CONTAINER_NAME" \
    createdb "$PGDATABASE"
}

# Run database CLI command.
#MISE depends = ["docker:ref", "docker:pg:start"]
#MISE depends_post = ["docker:unref"]
task_docker__pg__cli() {
  # shellcheck disable=SC1090
  test -n "${ENV_INIT_SCRIPT-}" && . "$ENV_INIT_SCRIPT"
  docker_exec_auto_tty \
    --env PGPASSWORD="${PGPASSWORD-}" \
    --env PGUSER="${PGUSER-}" \
    --env PGDATABASE="${PGDATABASE-}" \
    "$PG_CONTAINER_NAME" \
    psql "$@"
}

# Run database CLI command in local.
#MISE depends = ["docker:ref", "docker:pg:start"]
#MISE depends_post = ["docker:unref"]
task_docker__pg__cli2() {
  test -n "${ENV_INIT_SCRIPT-}" && . "$ENV_INIT_SCRIPT"
  PGPORT="$(pg_host_port)" || return 1
  export PGPORT
  "${MISE_BIN-mise}" exec -- psql "$@"
}

# Migrate database.
#MISE depends = ["docker:ref", "docker:pg:start"]
#MISE depends_post = ["docker:unref"]
task_docker__pg__migrate() {
  local dry_run=false
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (dry-run) dry_run=true;;
      ('?') return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  local port
  port="$(pg_host_port)" || return 1
  if "$dry_run"
  then
    psqldef \
      --host="$PGHOST" \
      --port="$port" \
      "$PGDATABASE" \
      --dry-run \
    | sed -e 's/^COMMIT;.*/ROLLBACK;/'
  else
    psqldef \
      --host="$PGHOST" \
      --port="$port" \
      "$PGDATABASE" \
      --apply
  fi
}

#endregion
