#!/usr/bin/env bash
set -- __MISE_TASKS_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ./.lib/utils.sh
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

# Run Debian Docker container.
#MISE depends = ["docker:ref"]
#MISE depends_post = ["docker:unref"]
task_docker__debian__run() {
  docker run --rm -it -v "$PWD:/work" "$(docker build --quiet --file ./debian.Dockerfile .)" "$@"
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

