#!/usr/bin/env sh
set -- __LIB_MISE_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
dir_d046da2="$PWD"
cd "$3" || exit; shift 3 # /shpp:sources

is_mise_project_dir() {
  local dir="${1-.}"

  # Configuration | mise-en-place https://mise.jdx.dev/configuration.html
  test -r "$dir"/mise.toml && return 0
  test -r "$dir"/.mise.toml && return 0
  test -r "$dir"/mise/config.toml && return 0
  test -r "$dir"/.mise/config.toml && return 0
  test -d "$dir"/mise/conf.d && return 0
  test -d "$dir"/.mise/conf.d && return 0
  test -r "$dir"/.config/mise.toml && return 0
  test -r "$dir"/.config/mise/config.toml && return 0
  test -d "$dir"/.config/mise/conf.d && return 0

  # File Tasks | mise-en-place https://mise.jdx.dev/tasks/file-tasks.html
  test -d "$dir"/mise-tasks && return 0
  test -d "$dir"/mise/tasks && return 0
  test -d "$dir"/.mise-tasks && return 0
  test -d "$dir"/.mise/tasks && return 0
  test -d "$dir"/.config/mise/tasks && return 0

  return 1
}

test_lib_mise_sh() {
  if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
  . ./assert.sh
  cd "$3" || exit; shift 3 # /shpp:sources

  assert_true -m "ae75223" is_mise_project_dir "$dir_d046da2"/..
  assert_true -m "8c7b0e9" test -d "$dir_d046da2"/../zsh/
  assert_false -m "7270bc9" is_mise_project_dir "$dir_d046da2"/../zsh/
  # Current dir: $PROJECT_DIR/.lib/
  assert_eq -m "d947b9c" .lib "$(basename "$PWD")"
  assert_false -m "aa33e96" is_mise_project_dir
}
