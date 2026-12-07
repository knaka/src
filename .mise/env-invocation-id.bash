# Set $INVOCATION_ID to the PID of the mise process followed by its start time, for mise to source with `_.source` in `[env]`, with `tools = true` so that procstart(1) installed by mise is on $PATH.
#
# Unlike `exec()` in `[env]`, this does not fail before procstart(1) is installed. Commands such as `mise tasks` do not install the tools, so procstart(1) may be missing. $INVOCATION_ID is then the PID alone, so that it is always set for the scripts sourced after this one. As a PID is reused, such an ID may name the directory of an earlier invocation, but only until procstart(1) is installed.

pid_c610080="${INVOCATION_PID:-${MISE_PID-}}"
if test -n "$pid_c610080"
then
  if command -v procstart >/dev/null 2>&1 && start_time_c610080="$(procstart "$pid_c610080")"
  then
    export INVOCATION_ID="$pid_c610080-$start_time_c610080"
  else
    export INVOCATION_ID="$pid_c610080"
  fi
fi
