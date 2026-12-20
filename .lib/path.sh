#!/usr/bin/env sh
# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_PATH_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

# Message for "${1:?...}" in a function that takes a path as its argument. The shell prints it after "1:", and exits.
readonly MSG_PATH_NOT_GIVEN="the path must be given"

# Set the caller's $path_rel to the path of the absolute target relative to the source, which defaults to the current directory. It runs no external command.
# Usage: mut_path_rel_from_abs target [source]
# Example: mut_path_rel_from_abs /usr/bin /usr/lib  # path_rel=../bin
mut_path_rel_from_abs() {
  : "${path_rel?$MSG_MUT_VAR_UNDECLARED}"
  local target="${1:?$MSG_PATH_NOT_GIVEN}"
  local source="${2:-$PWD}"
  local drive=
  if is_windows
  then
    case "$target" in
      (*:*)
        drive="${target%%:*}:"
        target="${target#*:}"
        ;;
    esac
    local source_drive
    source_drive="${source%%:*}:"
    if test -n "$drive" && ! test "$source_drive" = "$drive"
    then
      path_rel="$drive$target"
      return 0
    fi
    source="${source#*:}"
  fi

  # Same path
  if test "$target" = "$source"
  then
    path_rel="${drive}."
    return 0
  fi

  # Ensure paths don't have trailing slashes (except root)
  target="${target%/}"
  source="${source%/}"
  test -z "$target" && target="/"
  test -z "$source" && source="/"

  local common="$source"
  local back=
  local parent

  # Find common ancestor
  while :
  do
    # Check if target equals common
    if test "$target" = "$common"
    then
      break
    fi
    # Root is always a prefix of any absolute path
    if test "$common" = "/"
    then
      break
    fi
    # Check if target starts with common/
    case "$target" in
      ("$common"/*)
        break
        ;;
    esac
    # Go up one directory, as dirname(1) does: "/usr" goes up to "/", and a path without "/" has no parent.
    case "$common" in
      (*/*)
        parent="${common%/*}"
        test -z "$parent" && parent="/"
        ;;
      (*)
        parent="$common"
        ;;
    esac
    if test "$parent" = "$common"
    then
      # Reached root
      common="/"
      back="../${back}"
      break
    fi
    common="$parent"
    back="../${back}"
  done

  # Build the relative path
  if test "$target" = "$common"
  then
    # Target is an ancestor of source
    if test -z "$back"
    then
      path_rel="${drive}."
    else
      path_rel="${drive}${back%/}"
    fi
  else
    # Remove common prefix from target
    local suffix
    if test "$common" = "/"
    then
      suffix="${target#/}"
    else
      suffix="${target#"$common"/}"
    fi
    path_rel="${drive}${back}${suffix}"
  fi
}

# Output the path of the absolute target relative to the source, which defaults to the current directory.
# Usage: abs2rel target [source]
# Example: abs2rel /usr/bin /usr/lib  # => ../bin
abs2rel() {
  # Return a failure rather than exit, as "${1:?...}" of mut_path_rel_from_abs would.
  test -n "${1-}" || return 1
  local path_rel=
  mut_path_rel_from_abs "$@" || return
  printf '%s\n' "$path_rel"
}
