#!/usr/bin/env sh
# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_ENV_VAR_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Helpers for environment variables.

# Save the environment variable "$1" as it is, so that `restore_env` can bring it back after a hook changes it. Only the first call in a process tree saves it: SAVED_<name>_STATE, exported, records that it was saved and whether the variable was set, and SAVED_<name> its value. A child process, which sees the variable as a hook changed it, keeps what its ancestor saved.
# The state is kept apart from the value, as an unset or empty SAVED_<name> could not tell "not saved yet" from "saved, and unset or empty".
# Usage: save_env NAME
save_env() {
  case "$1" in
    (*[!A-Za-z0-9_]*|[0-9]*|'') echo "save_env: invalid variable name: $1" >&2; return 1;;
  esac
  eval "test \"\${SAVED_${1}_STATE+set}\"" && return 0
  if eval "test \"\${$1+set}\""
  then
    eval "SAVED_$1=\"\$$1\""
    eval "SAVED_${1}_STATE=set"
    export "SAVED_$1"
  else
    eval "SAVED_${1}_STATE=unset"
  fi
  export "SAVED_${1}_STATE"
}

# Bring the environment variable "$1" back to what `save_env` saved: export its value if it was set, or unset it if it was not. Do nothing if it was not saved.
# Usage: restore_env NAME
restore_env() {
  case "$1" in
    (*[!A-Za-z0-9_]*|[0-9]*|'') echo "restore_env: invalid variable name: $1" >&2; return 1;;
  esac
  local state_9d3b6e1
  eval "state_9d3b6e1=\"\${SAVED_${1}_STATE-}\""
  case "$state_9d3b6e1" in
    (set)
      eval "$1=\"\$SAVED_$1\""
      # shellcheck disable=SC2163 # Export the variable named by "$1".
      export "$1"
      ;;
    (unset) unset "$1";;
  esac
}
