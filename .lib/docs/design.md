# Design Notes

## `is_linux` ([utils.sh](../utils.sh "is_linux"))

`is_linux` checks only that `/proc/sys/kernel/ostype` exists. Other checks were tried and dropped:

- **`test -d /proc -a -d /sys/kernel`**: Some Linux environments in Docker containers lack `/sys/kernel`, so this check gives false negatives there.
- **The first line of `/proc/version` starting with `"Linux version "`**: This works, but it needs a `read` and a `case`. Checking for `/proc` alone is not enough, because MSYS2 (Cygwin) also has `/proc`. There, `/proc/version` starts with `"MSYS_NT-"` or `"CYGWIN_NT-"`.
- **Reading `/proc/sys/kernel/ostype` and comparing it with `Linux`**: This is the strictest check. The file's existence alone is enough in practice, though, so the read is skipped.

## `has_external_command` ([utils.sh](../utils.sh "has_external_command"))

`has_external_command` walks `$PATH` by itself, and looks for a regular, executable file in each directory. An empty entry in `$PATH` means the current directory, as POSIX specifies. A name that contains `/` is checked directly, without a search. Other ways were tried and dropped:

- **`which "$1"`**: `which` is not in POSIX. On dash and bash it is an external command, and minimal Debian-based images may not have it, since Debian once moved to deprecate the one in `debianutils`. On zsh it is a builtin that also reports functions, aliases and builtins, so the result differs by shell.
- **`env which "$1"`**: This skips zsh's builtin, but it still needs the external `which`.
- **`command which "$1"`**: `command` skips functions, but not builtins, so zsh's builtin `which` still runs.
- **`test -x "$(command -v "$1")"`**: `command -v` is in POSIX, but it reports a function or a builtin before an external command of the same name. For example, `command -v echo` prints `echo` on dash, not `/bin/echo`. It also costs a subshell.

Both `-f` and `-x` are tested, so that a directory with the search permission is not taken for a command. On MSYS2 (Cygwin), `test -f foo` also finds `foo.exe`, so no suffix handling is needed.
