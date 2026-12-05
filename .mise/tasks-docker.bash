#!/usr/bin/env bash
set -- __MISE_TASKS_DOCKER_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/invocation.sh
popd >/dev/null || exit

# Show the status of Docker.
task_docker__status() {
  docker info
}

# Start Docker.
task_docker__start() {
  if task_docker__status >/dev/null 2>&1
  then
    echo "Docker is already running." >&2
    return 0
  fi
  echo "Docker is not running. Starting Docker." >&2
  # Restart Docker from command line - Docker Desktop - Docker Community Forums https://forums.docker.com/t/restart-docker-from-command-line/9420/9
  if is_macos
  then
    open -a "Docker"
    while :
    do
      sleep 1
      if task_docker__status >/dev/null 2>&1
      then
        echo "Docker has started." >&2
        break
      fi
    done
  else
    echo "Not implemented." >&2
    return 1
  fi
}

# Stop Docker.
task_docker__stop() {
  if ! task_docker__status >/dev/null 2>&1
  then
    echo "Docker is not running." >&2
    return 0
  fi
  echo "Docker is running. Stopping Docker." >&2
  # Restart Docker from command line - Docker Desktop - Docker Community Forums https://forums.docker.com/t/restart-docker-from-command-line/9420/9
  if is_macos
  then
    killall "Docker Desktop"
  else
    echo "Not implemented." >&2
    return 1
  fi
}

# Take a reference to Docker for the tasks of this invocation, starting it if it is not running. Like reference counting, Docker already running counts as a reference held by someone else, so docker:unref stops Docker only if this invocation started it. Declared with `depends` by the tasks that need Docker, together with `depends_post = ["docker:unref"]` to drop the reference when they end, rather than run directly. The tasks must declare docker:unref themselves: as a post task of this task, it would run as soon as this task ends, while they still use Docker.
#MISE hide = true
#MISE env.INVOCATION_PID = "{{ mise_pid }}"
#MISE depends = ["invocation:init"]
task_docker__ref() {
  if task_docker__status >/dev/null 2>&1
  then
    echo "Docker is already running. Using the existing Docker." >&2
    return 0
  fi
  task_docker__start
  local dir
  dir="$(invocation_dir_path)" || return
  # Mark that this invocation started Docker, so that docker:unref stops it. Without the mark, Docker is left running.
  touch "$dir"/docker-started
}

# Drop the reference that docker:ref took for the tasks of this invocation, stopping Docker if it was the only one, i.e. if docker:ref started Docker.
#MISE hide = true
#MISE env.INVOCATION_PID = "{{ mise_pid }}"
# Run before invocation:cleanup, which removes the mark.
#MISE depends_post = ["invocation:cleanup"]
task_docker__unref() {
  local dir
  dir="$(invocation_dir_path)" || return
  test -e "$dir"/docker-started || return 0
  task_docker__stop
}
