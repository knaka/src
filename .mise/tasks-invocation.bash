#!/usr/bin/env bash
set -- __MISE_TASKS_INVOCATION_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
. ../.lib/invocation.sh
popd >/dev/null || exit

#MISE_ALL env.INVOCATION_PID = "{{ mise_pid }}"

# Create the directory shared by all the tasks started by one invocation of a task runner. Declared by them with `depends`, rather than run directly: mise runs it once, before all of them. See .lib/invocation.sh.
#MISE hide = true
task_invocation__init() {
  local dir
  dir="$(invocation_dir_path)" || return
  # A safety net for the directories that `invocation:cleanup` did not remove, e.g. when an invocation was interrupted: remove those untouched for a day.
  find "${dir%/*}" -maxdepth 1 -type d -name 'invocation-*' -mmin +1440 -exec rm -rf {} + 2>/dev/null || :
  mkdir -p "$dir"
}

# Remove the directory shared by the tasks of this invocation. Declared by them with `depends_post`, rather than run directly.
#MISE hide = true
task_invocation__cleanup() {
  local dir
  dir="$(invocation_dir_path)" || return
  rm -rf "$dir"
}
