#!/usr/bin/env bash
set -- __MISE_TASKS_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ./.lib/utils.sh
. ./.lib/invocation.sh
. ./.lib/docker.bash
. ./.lib/cui.sh
popd >/dev/null || exit

# Update documentation files.
task_doc() {
  mdpp --in-place --allow-remote \
    ./README.md \
    ./DEVELOPMENT.md \
    ./CLAUDE.md \
    #nop
}

PRJ_DIR_ID="$(realpath "$PROJECT_DIR" | cksum | cut -d " " -f 1)"
readonly PRJ_DIR_ID

# Docker prune.
task_docker__prune() {
  # Remove the dangling images one by one with `docker image rm`, not with `docker image prune`, as dkl (dockless) does not implement it as of 0.1.0: the API accepts the request but removes nothing.
  local ids
  ids="$(docker image ls --filter dangling=true --quiet)" || return
  if test -z "$ids"
  then
    echo "No dangling images." >&2
    return 0
  fi
  docker image ls --filter dangling=true
  prompt_confirm "Remove these images?" n || return 0
  # shellcheck disable=SC2086 # Split the list of image IDs, which have no spaces, into arguments.
  docker image rm $ids
}

# Run Debian Docker container.
task_docker__debian__run() {
  run_docker_container \
    --image="debian-$PRJ_DIR_ID" \
    --dockerfile=./debian.Dockerfile \
    --persist=.cache \
    --persist=.local \
    --persist=.rustup \
    --persist=.cargo \
    "$@"
}

# Run BusyBox Docker container.
task_docker__busybox__run() {
  # docker run --rm -it -v "$PWD:/work" "$(docker build --quiet --file ./busybox.Dockerfile .)" "$@"
  run_docker_container \
    --image="busybox" \
    --tag="stable-uclibc" \
    "$@"
}

# Run Arch Linux Docker container.
task_docker__archlinux__run() {
  # Arch Linux officially supports only x86-64, so the official image is amd64 only and runs under emulation on arm64 hosts. "Currently we have official packages optimized for the x86-64 architecture." — Arch Linux https://archlinux.org/
  # docker run --platform linux/amd64 --rm -it -v "$PWD:/work" "$(docker build  --platform linux/amd64 --quiet --file ./archlinux.Dockerfile .)" "$@"
  # dockless can now run amd64 images but cannot build them yet, so the official image is run as it is, instead of one built from archlinux.Dockerfile as above.
  docker_run_auto_tty --init --rm --volume="$PWD:/work" "archlinux:latest" "$@"
}

# Generate all the skills that are generated from the state of this project.
#MISE env.MISE_BIN = "{{ mise_bin }}"
#MISE dir = "{{ cwd }}"
task_skills__gen() {
  "${MISE_BIN-mise}" run "skills:*:gen"
}

# Task 1.
#MISE depends = ["invocation:init"]
#MISE depends_post = ["invocation:cleanup"]
task_task1() {
  local dir
  dir="$(invocation_dir_path)" || return
  echo Foo
  # Write to a temporary name, then rename, so that a reader never sees a partial file.
  echo "Hello from foo" >"$dir"/foo.txt.tmp
  mv "$dir"/foo.txt.tmp "$dir"/foo.txt
}

# Task 2.
#MISE depends = ["invocation:init", "task1"]
#MISE depends_post = ["invocation:cleanup"]
task_task2() {
  local dir
  dir="$(invocation_dir_path)" || return
  echo Bar "$(cat "$dir"/foo.txt)"
}

# Print the parent PID of the given process. Print nothing if the process does not exist.
parent_pid() {
  local pid="$1"
  if test -r /proc/"$pid"/ppid
  then
    # MSYS2 (Cygwin) has a file holding only the parent PID.
    cat /proc/"$pid"/ppid
  elif test -r /proc/"$pid"/status
  then
    # Linux. The "PPid:" line of the status file holds the parent PID.
    awk '/^PPid:/ { print $2 }' /proc/"$pid"/status
  else
    # macOS has no /proc. ps(1) there has no long options. `=` removes the header.
    ps -o ppid= -p "$pid" | awk '{ print $1 }'
  fi
}

# Print the command line, the command and its arguments, of the given process.
process_args() {
  local pid="$1"
  if test -r /proc/"$pid"/cmdline
  then
    # Linux and MSYS2. The arguments are separated, and ended, by NUL characters.
    tr '\0' ' ' </proc/"$pid"/cmdline | sed 's/ $//'
  else
    # macOS. `-ww` keeps ps(1) from cutting long lines to the terminal width.
    ps -ww -o args= -p "$pid"
  fi
}

task_search() {
  # Print the PIDs from this shell up through its ancestors, until a process with no parent.
  # $$ is the PID of the shell running this task. Bash 3 has no $BASHPID.
  local pid="$$" ppid
  echo "$pid $(process_args "$pid")"
  while ppid="$(parent_pid "$pid")" && test -n "$ppid"
  do
    # 0 means no parent, as for PID 1 on Linux and macOS.
    test "$ppid" = 0 && break
    # On MSYS2, a process started from Windows has the parent PID 1, which does not exist.
    test -n "$(parent_pid "$ppid" 2>/dev/null)" || break
    echo "$ppid $(process_args "$ppid")"
    pid="$ppid"
  done
}

# Install.
task_install() {
  "$MISE_BIN" run bin:install
  "$MISE_BIN" run go:install
  "$MISE_BIN" run rs:multicall:install
  "$MISE_BIN" run rs:install
  "$MISE_BIN" run lean:install
}
