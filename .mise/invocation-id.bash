# Set $INVOCATION_ID to the PID of the mise process followed by its start time, for mise to source with `_.source` in `[env]`, with `tools = true` so that procstart(1) installed by mise is on $PATH. Unlike `exec()` in `[env]`, this does not fail before procstart(1) is installed: $INVOCATION_ID is then left unset, and `invocation_dir_path` of .lib/invocation.sh uses the PID alone.

pid_c610080="${INVOCATION_PID:-${MISE_PID-}}"
if test -n "$pid_c610080" && command -v procstart >/dev/null 2>&1
then
  start_time_c610080="$(procstart "$pid_c610080")" || return
  export INVOCATION_ID="$pid_c610080-$start_time_c610080"
fi
