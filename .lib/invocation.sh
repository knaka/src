# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_INVOCATION_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# A directory shared by all the tasks started by one invocation of a task runner, through which they can pass data to one another.
#
# Nothing here depends on a particular task runner. The tasks of one invocation share the directory as long as they all get the same $INVOCATION_ID, or $INVOCATION_PID if it is not set. $INVOCATION_PID should be the PID of the task runner's process: it is the same for every task the process starts, and differs between invocations running at the same time. A nested invocation, such as the task runner called from a task, is another process, so its tasks get another directory. As a PID is reused after the process ends, $INVOCATION_ID can add something to it that tells the invocations apart, such as the start time of the process.
#
# The directory must be created before the tasks use it, and removed when the invocation ends, by whatever the task runner offers for that.
#
# With mise, for example, each task that uses the directory declares:
#   #MISE env.INVOCATION_PID = "{{ mise_pid }}"
#   #MISE depends = ["invocation:init"]
#   #MISE depends_post = ["invocation:cleanup"]
# where `invocation:init` and `invocation:cleanup`, in .mise/tasks-invocation.bash, create and remove the directory once per invocation.
#
# To tell an invocation from an earlier one with the same PID, `[env]` of the mise configuration can also set $INVOCATION_ID to the PID followed by the start time of the process. On Windows, it is the PID alone, as ps(1) of MSYS2 cannot tell the start time of a Windows process:
#   INVOCATION_ID = '{% if os() == "windows" %}{{ mise_pid }}{% else %}{{ mise_pid }}-{{ exec(command=`LANG=C ps -o lstart= -p ` ~ mise_pid ~ ` | cksum | cut -d " " -f 1`) }}{% endif %}'

# Print the path of the directory for the invocation $INVOCATION_ID, or $INVOCATION_PID if it is not set, without creating it.
invocation_dir_path() {
  local id="${INVOCATION_ID:-${INVOCATION_PID-}}"
  if test -z "$id"
  then
    echo "Neither INVOCATION_ID nor INVOCATION_PID is set. Set INVOCATION_PID to the PID of the task runner's process." >&2
    return 1
  fi
  local base="${TMPDIR:-/tmp}"
  echo "${base%/}/invocation-$id"
}
