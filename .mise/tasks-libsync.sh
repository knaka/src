#!/usr/bin/env sh
set -- _ecd1624 "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
. ../bin/libsync.sh
cd "$3" || exit; shift 3 # /shpp:sources

# <subcommand> [args...] Manage external library files fetched by git sparse checkout and tracked in .libsync.json. Subcommands: add, pull, diff, add-path, remove-path, list.
task_libsync() {
  libsync "$@"
}
