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

# Whether the Docker Desktop CLI, `docker desktop`, is available. It comes with Docker Desktop 4.37 and later on macOS, Windows and Linux, and starts and stops Docker Desktop without administrator privileges. — Docker Desktop CLI | Docker Docs https://docs.docker.com/desktop/features/desktop-cli/
has_docker_desktop_cli_5e1a7c2() {
  docker desktop version >/dev/null 2>&1
}

# Whether the service of the current user's systemd instance, which runs without root privileges, exists.
has_user_systemd_service_5e1a7c2() {
  systemctl --user cat "$1" >/dev/null 2>&1
}

# Wait until Docker responds.
wait_docker_running_5e1a7c2() {
  until task_docker__status >/dev/null 2>&1
  do
    sleep 1
  done
}

# Start Docker. Docker Desktop is started with its CLI if available. Otherwise, on macOS, Docker Desktop is opened; on Linux, the service of Docker Desktop or of rootless Docker in the user's systemd instance is started, or, failing those, the system's Docker Engine is started with sudo, which requires root privileges.
task_docker__start() {
  if task_docker__status >/dev/null 2>&1
  then
    echo "Docker is already running." >&2
    return 0
  fi
  echo "Docker is not running. Starting Docker." >&2
  if has_docker_desktop_cli_5e1a7c2
  then
    # Waits until Docker Desktop has started.
    docker desktop start
  elif is_macos
  then
    open -a "Docker"
  elif is_linux
  then
    if has_user_systemd_service_5e1a7c2 docker-desktop.service
    then
      # Docker Desktop for Linux. — Start Docker Desktop | Docker Docs https://docs.docker.com/desktop/setup/install/linux/
      systemctl --user start docker-desktop
    elif has_user_systemd_service_5e1a7c2 docker.service
    then
      # Rootless Docker. — Rootless mode | Docker Docs https://docs.docker.com/engine/security/rootless/
      systemctl --user start docker
    else
      sudo systemctl start docker
    fi
  else
    echo "Cannot start Docker: Docker Desktop with its CLI, \`docker desktop\`, is required on this platform." >&2
    return 1
  fi
  wait_docker_running_5e1a7c2
  echo "Docker has started." >&2
}

# Stop Docker, in the same way as docker:start starts it.
task_docker__stop() {
  if ! task_docker__status >/dev/null 2>&1
  then
    echo "Docker is not running." >&2
    return 0
  fi
  echo "Docker is running. Stopping Docker." >&2
  if has_docker_desktop_cli_5e1a7c2
  then
    docker desktop stop
  elif is_macos
  then
    # Restart Docker from command line - Docker Desktop - Docker Community Forums https://forums.docker.com/t/restart-docker-from-command-line/9420/9
    killall "Docker Desktop"
  elif is_linux
  then
    if has_user_systemd_service_5e1a7c2 docker-desktop.service
    then
      systemctl --user stop docker-desktop
    elif has_user_systemd_service_5e1a7c2 docker.service
    then
      systemctl --user stop docker
    else
      # Stop the socket as well, or a connection to it starts Docker again.
      sudo systemctl stop docker.socket docker
    fi
  else
    echo "Cannot stop Docker: Docker Desktop with its CLI, \`docker desktop\`, is required on this platform." >&2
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
