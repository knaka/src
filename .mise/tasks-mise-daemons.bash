#!/usr/bin/env bash
set -- __MISE_TASKS_MISE_DAEMONS_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

#MISE_ALL env.MISE_BIN = "{{ mise_bin }}"
#MISE_ALL env.INVOCATION_PID = "{{ mise_pid }}"

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/invocation.sh
popd >/dev/null || exit

# Print the status of the project daemon $1, such as "running" or "stopped", or nothing if it is not declared. Fails if the status cannot be read, so that the caller does not take an unknown status for a stopped daemon.
daemon_status() {
  local json
  json="$("${MISE_BIN-mise}" daemons --json)" || return 1
  printf '%s\n' "$json" | jq --raw-output --arg name "$1" '.[] | select(.name == $name) | .status'
}

# Fail unless exactly one daemon name is given.
check_daemon_name() {
  if test $# -ne 1 || test -z "$1"
  then
    echo "Give one daemon name, e.g. depends = [\"daemon:ref postgres\"]." >&2
    return 1
  fi
}

# NAME: Take a reference to the project daemon NAME for the tasks of this invocation, starting it if it is not running. Like docker:ref, the daemon already running counts as a reference held by someone else, so daemon:unref stops it only if this invocation started it. Declared with `depends = ["daemon:ref NAME"]` by the tasks that need the daemon, together with `depends_post = ["daemon:unref NAME"]`.
#MISE hide = true
#MISE depends = ["invocation:init"]
task_daemon__ref() {
  check_daemon_name "$@" || return
  local name="$1"
  local status
  status="$(daemon_status "$name")" || return
  if test "$status" = running
  then
    echo "Daemon \"$name\" is already running. Using the existing one." >&2
    return 0
  fi
  "${MISE_BIN-mise}" daemons start "$name"
  local dir
  dir="$(invocation_dir_path)" || return
  # Mark that this invocation started the daemon, so that daemon:unref stops it. Without the mark, the daemon is left running.
  touch "$dir/daemon-started-$name"
}

# NAME: Drop the reference that daemon:ref took for the tasks of this invocation, stopping the project daemon NAME if daemon:ref started it.
#MISE hide = true
# Run before invocation:cleanup, which removes the mark.
#MISE depends_post = ["invocation:cleanup"]
task_daemon__unref() {
  check_daemon_name "$@" || return
  local name="$1"
  local dir
  dir="$(invocation_dir_path)" || return
  test -e "$dir/daemon-started-$name" || return 0
  "${MISE_BIN-mise}" daemons stop "$name"
}
