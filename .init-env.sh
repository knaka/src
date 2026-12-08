#!/usr/bin/env sh
set -- __INIT_ENV_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ./.lib "$OLDPWD" "$@" # shpp:sources
. ./.lib/app-env.sh
. ./.lib/app-env-file.sh
cd "$3" || exit; shift 3 # /shpp:sources

init_docker_ee1fa30() {
  if ! test "${DOCKER_CONTEXT+set}" && command -v docker >/dev/null 2>&1
  then
    DOCKER_CONTEXT="$(docker context show)"
    export DOCKER_CONTEXT
  fi

  case "${DOCKER_CONTEXT-}" in
    (dockless)
      # Use the classic builder, not BuildKit. As of dkl (dockless) 0.1.0, whose README lists BuildKit in its API as not yet supported, dkl has the classic builder only, and BuildKit run by buildx in a dkl container fails, as dkl does not implement the xattr system calls it uses. The variable is exported so that every docker(1) call that runs in this environment sees it.
      export DOCKER_BUILDKIT=0
      ;;
  esac
}

add_app_env_hook init_docker_ee1fa30
