#!/usr/bin/env bash
set -- _BIN_CMDBLK_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

take_reversed_blocks() { local count="$1"; awk -v count="$count" '
done {
  next
}
{
  lines[n++] = $0
  # In reverse, the working directory line follows the "$" line of its prompt.
  if ($0 ~ /^[~\/]/ && lines[n - 2] ~ /^\$( |$)/) {
    # Remove the working directory line.
    n --
    for (i = 0; i < n; i ++) {
      print lines[i]
    }
    if (++ printed > count) {
      done = 1
    }
    n = 0
  }
}
'
}

# Print the last N command blocks (1 by default) of the terminal transcript read from stdin.
# A block is a prompt with the command line entered at it, followed by the output of the command. The prompt takes two lines: the working directory, which starts with "~" or "/", then "$" and the command line. Only the "$" line of a prompt is printed. The empty prompt at the end of the transcript is printed as well, to show that the last command has finished.
# Usage: cmdblk [<count>] <transcript
cmdblk() {
  local count="${1:-1}"
  case "$count" in
    (*[!0-9]*) count=0;;
  esac
  if ! test "$count" -gt 0
  then
    echo "Specify a positive number of blocks: $1" >&2
    return 1
  fi
  # Read the transcript backwards, so that a block is complete when its prompt is reached. awk reads to the end even after enough blocks, so that `tail -r` does not fail with SIGPIPE under pipefail.
  echo '````console'
  {
    cat
    # The input may lack a trailing newline.
    echo
  } \
  | tail -r \
  | awk 'NF {should_print = 1} should_print' \
  | take_reversed_blocks "$count" \
  | tail -r
  echo '````'
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 cmdblk "$@"
fi
