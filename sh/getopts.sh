#!/usr/bin/env sh
set -- _d59f639 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

# Helpers を使う
do_getopts() {
  local foobar=""
  local x=
  local verbose=false
  local OPT OPTARG; OPTIND=1; while getopts :-:x: OPT
  do
    getopts_long foobar: verbose
    # case "$OPT" in (-|\?|:) OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}";; esac
    case "$OPT" in
      (x) x="$OPTARG";;
      (y) ;;
      (foobar) foobar="$OPTARG";;
      (verbose) verbose=true;;
      (*) getopts_error; return;;
      # (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  echo "$foobar, $x, $verbose"
}

# Helpers を使わない
do_getopts2() {
  local foo=""
  local OPT OPTARG; OPTIND=1; while getopts :-: OPT
  do
    case "$OPT" in (-|\?|:) OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}";; esac
    case "$OPT" in
      (foo) foo="$OPTARG";;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  echo "e2224bf $foo"
}

doit() {
  local short_opts="x:y"
  local OPT OPTARG; OPTIND=1; while getopts :-:"$short_opts" OPT
  do
    getopts_long foobar: verbose
    # case "$OPT" in (-|\?|:) OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}";; esac
    callback
    getopts_error
    return 1
  done
  shift $((OPTIND-1))
}

do_getopts3() {
  local foobar=
  local x=
  local verbose=false
  getopts_2e168b6() {
    local OPT OPTARG
    while getopts :-:x: OPT
    do
      case "$OPT" in (-|\?|:) OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}";; esac
      case "$OPT" in
        (x) x="$OPTARG";;
        (foobar) foobar="$OPTARG";;
        (verbose) verbose=true;;
        (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
      esac
    done
  }
  OPTIND=1; getopts_2e168b6 "$@" || return; shift "$((OPTIND-1))"
  echo "291625a $foobar, $x, $verbose - $*"
}

mut_vars_getopts_insecure() {
  local OPT OPTARG
  # Hash-suffixed, so that they do not shadow the caller's variables named by the options.
  local name_5b3e1c8 val_5b3e1c8 rest_5b3e1c8
  while getopts :-: OPT
  do
    case "$OPT" in
      (\?)
        echo "short opts not allowed: $OPTARG" >&2
        return 1
        ;;
      ('-')
        # shellcheck disable=SC2034 # Used in eval below.
        case "$OPTARG" in
          (*=*) val_5b3e1c8="${OPTARG#*=}";;
          (*) val_5b3e1c8=;;
        esac
        # The variable name is the option name with each "-" replaced by "_", as in --config-path for $config_path.
        rest_5b3e1c8="${OPTARG%%=*}"
        name_5b3e1c8=
        while :
        do
          case "$rest_5b3e1c8" in
            (*-*)
              name_5b3e1c8="$name_5b3e1c8${rest_5b3e1c8%%-*}_"
              rest_5b3e1c8="${rest_5b3e1c8#*-}"
              ;;
            (*)
              name_5b3e1c8="$name_5b3e1c8$rest_5b3e1c8"
              break
              ;;
          esac
        done
        # Reject a name that is not a valid variable name before it reaches eval.
        case "$name_5b3e1c8" in
          (""|[0-9]*|*[!A-Za-z0-9_]*)
            echo "$0: illegal option -- ${OPTARG%%=*}" >&2
            return 1
            ;;
        esac
        if ! eval "test \"\${$name_5b3e1c8+set}\""
        then
          echo "$0: illegal option -- ${OPTARG%%=*}" >&2
          return 1
        fi
        # A variable holding "true" or "false" is a flag, which the option turns on. Any other variable takes the value.
        eval "rest_5b3e1c8=\"\$$name_5b3e1c8\""
        case "$rest_5b3e1c8" in
          (true|false) eval "$name_5b3e1c8=true";;
          (*) eval "$name_5b3e1c8=\$val_5b3e1c8";;
        esac
        ;;
      (*)
        echo "not reached" >&2
        return 1
        ;;
    esac
  done
}

do_getopts4() {
  local config_path=
  local verbose=false
  local x=
  OPTIND=1; mut_vars_getopts_insecure "$@" || return; shift "$((OPTIND-1))"
  echo "291625a $config_path, $verbose - $*"
}

do_getopts5() {
  local x=false
  local y=
  local config_path=
  local verbose=false
  local my_file=
  local v=0
  local OPTIND=1
  GETOPTS_APPEND_SEPARATOR=',' mut_vars_getopts xy:v# config-path: verbose my-file+ -- "$@" || return
  shift "$((OPTIND-1))"
  echo "c0b6b60 $x, $y, v: $v, $config_path, $verbose, my_file: <$my_file> - $*"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (getopts.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  do_getopts5 "$@"
fi
