# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_INVOCATION_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# A directory shared by all the tasks started by one invocation of a task runner, through which they can pass data to one another.
#
# Nothing here depends on a particular task runner. The tasks of one invocation share the directory as long as they all get the same $INVOCATION_PID, which should be the PID of the task runner's process: it is the same for every task the process starts, and differs between invocations running at the same time. A nested invocation, such as the task runner called from a task, is another process, so its tasks get another directory.
#
# The directory must be created before the tasks use it, and removed when the invocation ends, by whatever the task runner offers for that.
#
# With mise, for example, each task that uses the directory declares:
#   #MISE env.INVOCATION_PID = "{{ mise_pid }}"
#   #MISE depends = ["invocation:init"]
#   #MISE depends_post = ["invocation:cleanup"]
# where `invocation:init` and `invocation:cleanup`, in .mise/tasks-invocation.bash, create and remove the directory once per invocation.

# Print the path of the directory for the invocation $INVOCATION_PID, without creating it.
invocation_dir_path() {
  if test -z "${INVOCATION_PID-}"
  then
    echo "INVOCATION_PID is not set. Set it to the PID of the task runner's process." >&2
    return 1
  fi
  local base="${TMPDIR:-/tmp}"
  echo "${base%/}/invocation-$INVOCATION_PID"
}
