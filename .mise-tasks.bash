#!/usr/bin/env bash
set -- __MISE_TASKS_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ./.lib/utils.sh
. ./.lib/datetime.sh
. ./.lib/invocation.sh
. ./.lib/app-env.sh
popd >/dev/null || exit

# Update documentation files.
task_doc() {
  mdpp --in-place --allow-remote \
    ./README.md \
    ./DEVELOPMENT.md \
    ./CLAUDE.md \
    #nop
}

# Build the image from the Dockerfile and tag it with the name, only when the image is missing or older than the Dockerfile, as `docker build` of dkl takes long even when every step is cached. The build context is the current directory, but only the Dockerfile is compared: changes of the files that it copies from the context do not trigger a build. The build output goes to stderr so that it does not mix with the caller's output.
# Usage: docker_build_if_outdated <image> <dockerfile>
docker_build_if_outdated() {
  local image="$1"
  local dockerfile="$2"
  local created_at
  local mtime
  last_mod_epoch -v mtime "$dockerfile" || return
  # .Created is an ISO 8601 datetime in UTC.
  if ! created_at="$(docker image inspect --format '{{.Created}}' "$image" 2>/dev/null)" \
    || ! iso_to_epoch -v created_at "$created_at" \
    || test "$created_at" -lt "$mtime"
  then
    docker build --quiet --tag "$image" --file "$dockerfile" . >&2 || return
  fi
}

task_docker__prune() {
  docker image ls --filter dangling=true 
  docker image prune             # remove dangling images (asks for confirmation)
  # docker image prune --force     # the same, without confirmation
  # docker image prune --all       # also remove named images that no container uses
  # docker image prune --all --filter "until=168h"   # only those created more than 7 days ago
}

PRJ_DIR_ID="$(realpath "$PROJECT_DIR" | cksum | cut -d " " -f 1)"
readonly PRJ_DIR_ID

# Run Debian Docker container.
# #MISE depends = ["docker:ref"]
# #MISE depends_post = ["docker:unref"]
task_docker__debian__run() {
  local image="debian-$PRJ_DIR_ID"
  docker_build_if_outdated "$image" ./debian.Dockerfile || return
  # MISE_RAW=1: mise inside dkl (dockless) 0.1.0 fails to start a task with "Protocol not supported (os error 93)", as dkl does not support socketpair(2) of SOCK_SEQPACKET. Raw mode starts a task in another way that works there, but only for a task with a shebang.
  docker run --rm -it -v "$PWD:/work" -e MISE_RAW=1 "$image:latest" "$@"
}

# Run BusyBox Docker container.
#MISE depends = ["docker:ref"]
#MISE depends_post = ["docker:unref"]
task_docker__busybox__run() {
  docker run --rm -it -v "$PWD:/work" "$(docker build --quiet --file ./busybox.Dockerfile .)" "$@"
}

# Run Arch Linux Docker container.
#MISE depends = ["docker:ref"]
#MISE depends_post = ["docker:unref"]
task_docker__archlinux__run() {
  # Arch Linux officially supports only x86-64, so the official image is amd64 only and runs under emulation on arm64 hosts. "Currently we have official packages optimized for the x86-64 architecture." — Arch Linux https://archlinux.org/
  docker run --platform linux/amd64 --rm -it -v "$PWD:/work" "$(docker build  --platform linux/amd64 --quiet --file ./archlinux.Dockerfile .)" "$@"
}

# Generate all the skills that are generated from the state of this project.
#MISE env.MISE_BIN = "{{ mise_bin }}"
#MISE dir = "{{ cwd }}"
task_skills__gen() {
  "${MISE_BIN-mise}" run "skills:*:gen"
}

# Task 1.
#MISE env.INVOCATION_PID = "{{ mise_pid }}"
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
#MISE env.INVOCATION_PID = "{{ mise_pid }}"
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
