#!/usr/bin/env sh
# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_APP_ENV_FILE_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
. ./app-env.sh
cd "$3" || exit; shift 3 # /shpp:sources

# ==========================================================================
#region .env* file management

# The names of the variables that load_env_file has set, each followed by a space, so that load_dotenv can tell them from those set otherwise, e.g. on the command line.
dotenv_loaded_keys_8005f70=

# Load environment variables from the specified file, and export them. A variable that already has a non-empty value is left as it is.
load_env_file() {
  if ! test -r "$1"
  then
    return 0
  fi
  local line
  local key
  local value
  while read -r line
  do
    key="${line%%=*}"
    if test -z "$key" || test "$key" = "$line"
    then
      continue
    fi
    value="$(eval "echo \"\${$key:=}\"")"
    # Do not overwrite an existing, previously set value.
    if test -n "$value"
    then
      continue
    fi
    eval "$line"
    # Export it, so that the commands that the script runs see it as well.
    # shellcheck disable=SC2163 # Export the variable named by $key.
    export "$key"
    dotenv_loaded_keys_8005f70="$dotenv_loaded_keys_8005f70$key "
  done <"$1"
}

# The $APP_ENV for which load_dotenv has loaded the files, prefixed with "set:", or "unset" if it was not set, or empty if they have not been loaded yet.
dotenv_loaded_app_env_8005f70=

# Load environment variables from .env* files. Variables that are already set, e.g. on the command line, take precedence over the files. Called again after $APP_ENV has changed, it loads the files for the new $APP_ENV in place of those for the old one: the variables it set from the old files are unset first, so they take the values in the new files, while the variables set otherwise keep theirs.
load_dotenv() {
  local app_env="unset"
  test "${APP_ENV+set}" = set && app_env="set:$APP_ENV"
  test "$app_env" = "$dotenv_loaded_app_env_8005f70" && return 0
  local key
  for key in $dotenv_loaded_keys_8005f70
  do
    # $APP_ENV itself is the variable that has just been changed.
    test "$key" = APP_ENV && continue
    unset "$key"
  done
  dotenv_loaded_keys_8005f70=
  # Load the files in the order of priority.
  if test "${APP_ENV+set}" = set
  then
    load_env_file "${PROJECT_DIR-.}"/.env."$APP_ENV".session
    load_env_file "${PROJECT_DIR-.}"/.env."$APP_ENV".local
  fi
  if test "${APP_ENV+set}" != set || test "${APP_ENV}" != "test"
  then
    load_env_file "${PROJECT_DIR-.}"/.env.session
    load_env_file "${PROJECT_DIR-.}"/.env.local
  fi
  if test "${APP_ENV+set}" = set
  then
    load_env_file "${PROJECT_DIR-.}"/.env."$APP_ENV"
  fi
  # shellcheck disable=SC1091
  load_env_file "${PROJECT_DIR-.}"/.env
  # Record $APP_ENV after loading, as a file may set it.
  app_env="unset"
  test "${APP_ENV+set}" = set && app_env="set:$APP_ENV"
  dotenv_loaded_app_env_8005f70="$app_env"
}

add_app_env_hook load_dotenv

#endregion
