#!/usr/bin/env sh
set -- _2c88569 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources
# Collections held in a single string, for shells without arrays, which the mut_<variable>_<verb> functions set or update in the caller's variable of the name, as $vec. The caller declares the variable with `local` first.
# A vector is a string of items, each followed by the unit separator ($CH_US), such as "a␟b␟c␟". A map is a vector of keys and values in turn, that is, a property list, such as "key1␟value1␟key2␟value2␟", whose separator can be changed with "-s".

# Messages for "${1?...}" in a function that takes a key or a value of a map as its argument. The shell prints them after "1:" or "2:", and exits.
readonly MSG_MAP_KEY_NOT_GIVEN="the key must be given"
readonly MSG_MAP_VALUE_NOT_GIVEN="the value must be given"

# ==========================================================================
#region Vector.

# Set the caller's $vec to a vector of the arguments.
# Usage: mut_vec_new [item...]
mut_vec_new() {
  : "${vec?$MSG_MUT_VAR_UNDECLARED}"
  vec=
  mut_vec_add "$@"
}

# Add the arguments to the end of the caller's $vec.
# Usage: mut_vec_add [item...]
mut_vec_add() {
  : "${vec?$MSG_MUT_VAR_UNDECLARED}"
  while test $# -gt 0
  do
    vec="$vec$1$CH_US"
    shift
  done
}

# Check if the caller's $vec is empty.
# Usage: vec_is_empty
vec_is_empty() {
  test -z "${vec?$MSG_MUT_VAR_UNDECLARED}"
}

# Get the separator of the vector, which is its last character, as every item is followed by it. It is empty if the vector is empty. Setting IFS to it splits the vector into its items, also a map or its keys with a separator given with "-s".
# Usage: reply_vec_separator vector
reply_vec_separator() {
  REPLY="${1#"${1%?}"}"
}

# Get the first item of the vector, as car of Lisp does. Fail if the vector is empty. The separator is taken from the vector, as reply_vec_separator does.
# Usage: reply_vec_head vector
reply_vec_head() {
  local sep="${1#"${1%?}"}"
  REPLY=
  test -n "$sep" || return 1
  REPLY="${1%%"$sep"*}"
}

# Get the vector of the items after the first, as cdr of Lisp does. Fail if the vector is empty. The separator is taken from the vector, as reply_vec_separator does.
# Usage: reply_vec_tail vector
reply_vec_tail() {
  local sep="${1#"${1%?}"}"
  REPLY=
  test -n "$sep" || return 1
  REPLY="${1#*"$sep"}"
}

# Sort the items of the caller's $vec.
# Usage: mut_vec_sort
mut_vec_sort() {
  : "${vec?$MSG_MUT_VAR_UNDECLARED}"
  # sort(1) of GNU, BSD and BusyBox reads and writes the items separated by NUL characters with -z.
  vec="$(printf '%s' "$vec" | tr "$CH_US" '\0' | sort -z | tr '\0' "$CH_US")"
}

# Run the command given once for each item of the caller's $vec, with the item as the argument. The command defaults to "_".
# Usage: vec_each [command]
vec_each() {
  # Give the local variables unique names, so that they do not shadow the variables which the command refers to.
  local cmd_4c1e2a7="${1-_}"
  local item_4c1e2a7
  # Split the vector without expanding the glob patterns in it, and run the command as the shell was.
  local glob_was_enabled_4c1e2a7=false
  case "$-" in (*f*) ;; (*) glob_was_enabled_4c1e2a7=true; set -f;; esac
  local IFS="$CH_US"
  for item_4c1e2a7 in ${vec?$MSG_MUT_VAR_UNDECLARED}
  do
    unset IFS
    "$glob_was_enabled_4c1e2a7" && set +f
    "$cmd_4c1e2a7" "$item_4c1e2a7"
  done
  "$glob_was_enabled_4c1e2a7" && set +f
}

#endregion

# ==========================================================================
#region Map, an associative array implemented as a property list.

# Set the caller's $map to a map of the arguments, which are keys and values in turn.
# Usage: mut_map_new [-s separator] [key value...]
mut_map_new() {
  : "${map?$MSG_MUT_VAR_UNDECLARED}"
  local sep="$CH_US" OPT
  OPTIND=1; while getopts s:-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (s|sep|separator) sep="$OPTARG";;
      (?) return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  map=
  while test $# -gt 0
  do
    map="$map$1$sep"
    shift
  done
}

# Put the value for the key in the caller's $map, replacing the current one if any. The entry is moved to the end of the map.
# Usage: mut_map_put [-s separator] key value
mut_map_put() {
  : "${map?$MSG_MUT_VAR_UNDECLARED}"
  local sep="$CH_US" OPT
  OPTIND=1; while getopts s:-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (s|sep|separator) sep="$OPTARG";;
      (?) return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  local key="${1?$MSG_MAP_KEY_NOT_GIVEN}"
  local value="${2?$MSG_MAP_VALUE_NOT_GIVEN}"
  # Split the map without expanding the glob patterns in it.
  # shellcheck disable=SC2034 # shellstate_restore reads it.
  local shellstate=
  mut_shellstate_set_noglob
  local IFS="$sep"
  local new=
  local item k=""
  local is_key=true
  # A field left over at the end, which Zsh splits after the last separator, is dropped as a key without a value.
  for item in $map
  do
    if "$is_key"
    then
      k="$item"
      is_key=false
    else
      test "$k" = "$key" || new="$new$k$sep$item$sep"
      is_key=true
    fi
  done
  shellstate_restore
  map="$new$key$sep$value$sep"
}

# Set the caller's $map_value to the value for the key in the caller's $map. Fail if the key is not found.
# Usage: mut_map_value_get [-s separator] key
mut_map_value_get() {
  : "${map_value?$MSG_MUT_VAR_UNDECLARED}"
  local sep="$CH_US" OPT
  OPTIND=1; while getopts s:-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (s|sep|separator) sep="$OPTARG";;
      (?) return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  local key="${1?$MSG_MAP_KEY_NOT_GIVEN}"
  # shellcheck disable=SC2034 # shellstate_restore reads it.
  local shellstate=
  mut_shellstate_set_noglob
  local IFS="$sep"
  local item k=""
  local is_key=true found=false
  for item in ${map?$MSG_MUT_VAR_UNDECLARED}
  do
    if "$is_key"
    then
      k="$item"
      is_key=false
    else
      if test "$k" = "$key"
      then
        map_value="$item"
        found=true
        break
      fi
      is_key=true
    fi
  done
  shellstate_restore
  "$found"
}

# Output the value for the key in the caller's $map. Fail if the key is not found.
# Usage: map_value_get [-s separator] key
map_value_get() {
  local map_value=
  mut_map_value_get "$@" || return
  printf '%s\n' "$map_value"
}

# Set the caller's $map_keys to the keys of the caller's $map, as a vector separated by the same separator.
# Usage: mut_map_keys_get [-s separator]
mut_map_keys_get() {
  : "${map_keys?$MSG_MUT_VAR_UNDECLARED}"
  local sep="$CH_US" OPT
  OPTIND=1; while getopts s:-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (s|sep|separator) sep="$OPTARG";;
      (?) return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  # shellcheck disable=SC2034 # shellstate_restore reads it.
  local shellstate=
  mut_shellstate_set_noglob
  local IFS="$sep"
  local item k=""
  local is_key=true
  map_keys=
  for item in ${map?$MSG_MUT_VAR_UNDECLARED}
  do
    if "$is_key"
    then
      k="$item"
      is_key=false
    else
      map_keys="$map_keys$k$sep"
      is_key=true
    fi
  done
  shellstate_restore
}

# Output the keys of the caller's $map, as a vector separated by the same separator.
# Usage: map_keys_get [-s separator]
map_keys_get() {
  local map_keys=
  mut_map_keys_get "$@" || return
  printf '%s\n' "$map_keys"
}

#endregion
