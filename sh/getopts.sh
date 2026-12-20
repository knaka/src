#!/usr/bin/env sh
set -- _d59f639 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

# Split a long option "--name=value", which getopts gives as OPT="-" and OPTARG="name=value", into OPT="name" and OPTARG="value", so that it can be handled like a short option. The arguments list the accepted long option names, each followed by ":" if it takes a value, as in an optstring (e.g. `getopts_split_long foobar: verbose`). Errors are reported the way getopts does in silent mode: OPT becomes "?" for an unknown name, ":" for a missing value and "=" for a value given to an option that takes none, with OPTARG holding the name. An option without a value gets an empty OPTARG. Does nothing when OPT is not "-".
getopts_split_long() {
  test "$OPT" = "-" || return 0
  local name="${OPTARG%%=*}" spec
  for spec in "$@"
  do
    case "$spec" in
      ("$name:")
        case "$OPTARG" in
          (*=*) OPT="$name"; OPTARG="${OPTARG#*=}";;
          (*) OPT=":"; OPTARG="$name";;
        esac
        return 0;;
      ("$name")
        case "$OPTARG" in
          (*=*) OPT="="; OPTARG="$name";;
          (*) OPT="$name"; OPTARG=;;
        esac
        return 0;;
    esac
  done
  OPT="?"
  OPTARG="$name"
}

# Print the error message for the option getopts rejected, judging from $OPT and $OPTARG, and return 1. Meant for the catch-all branch of the case in a getopts loop whose optstring starts with ":".
getopts_print_error() {
  case "$OPT" in
    (":") echo "$0: option requires an argument -- $OPTARG" >&2;;
    ("?") echo "$0: illegal option -- $OPTARG" >&2;;
    ("=") echo "$0: option doesn't allow an argument -- $OPTARG" >&2;;
    (*) echo "$0: illegal option -- $OPT" >&2;;
  esac
  return 1
}

do_getopts() {
  local foobar=""
  local x=
  local verbose=false
  local OPT OPTARG; OPTIND=1; while getopts :-:x: OPT
  do
    getopts_split_long foobar: verbose
    case "$OPT" in
      (x) x="$OPTARG";;
      (y) ;;
      (foobar) foobar="$OPTARG";;
      (verbose) verbose=true;;
      (*) getopts_print_error; return;;
    esac
  done
  shift $((OPTIND-1))
  echo "$foobar, $x, $verbose"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (getopts.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  do_getopts "$@"
fi
