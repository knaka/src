# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- _BIN_VW_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# File viewer.

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/extension.sh
cd "$3" || exit; shift 3 # /shpp:sources

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./ed.sh
cd "$3" || exit; shift 3 # /shpp:sources

vw() {
  init_temp_dir
  local file_path
  if test $# -ge 1
  then
    file_path="$TEMP_DIR"/"(readonly) $(basename "$1")"
    cat "$@" >"$file_path"
  else
    # Stdin can be read only once, so save it first, then name it with an extension guessed from its content so that the editor picks a language mode.
    local stdin="$TEMP_DIR"/stdin
    cat >"$stdin"
    file_path="$TEMP_DIR"/"(stdin) $(guess_extension "$stdin")"
    mv "$stdin" "$file_path"
  fi
  chmod 444 "$file_path"
  ed --block "$file_path"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (vw.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  vw "$@"
fi
