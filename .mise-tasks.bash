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
#MISE depends = ["docker:start:temp"]
#MISE depends_post = ["docker:stop:temp"]
task_docker__debian__run() {
  docker run --rm -it -v "$PWD:/work" "$(docker build --quiet --file ./debian.Dockerfile .)" "$@"
}

# Run BusyBox Docker container.
#MISE depends = ["docker:start:temp"]
#MISE depends_post = ["docker:stop:temp"]
task_docker__busybox__run() {
  docker run --rm -it -v "$PWD:/work" "$(docker build --quiet --file ./busybox.Dockerfile .)" "$@"
}

# Run Arch Linux Docker container.
#MISE depends = ["docker:start:temp"]
#MISE depends_post = ["docker:stop:temp"]
task_docker__archlinux__run() {
  # Arch Linux officially supports only x86-64, so the official image is amd64 only and runs under emulation on arm64 hosts. "Currently we have official packages optimized for the x86-64 architecture." — Arch Linux https://archlinux.org/
  docker run --platform linux/amd64 --rm -it -v "$PWD:/work" "$(docker build  --platform linux/amd64 --quiet --file ./archlinux.Dockerfile .)" "$@"
}

# [--cleanup-tag] [tags...] Delete the GitHub releases of the tags, e.g. v0.9.1, after a confirmation. If no tag is given, choose the releases from a list. --cleanup-tag also deletes the tags on GitHub.
task_release__delete() {
  local cleanup_tag=false
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (cleanup-tag) cleanup_tag=true;;
      (*) echo "Unexpected option: $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  if test $# -eq 0
  then
    local releases
    releases="$(gh release list --limit 1000 --json tagName --jq '.[].tagName')"
    if test -z "$releases"
    then
      echo "No releases found." >&2
      return 0
    fi
    local selected
    selected="$(echo "$releases" | gum choose --no-limit --header "Releases to delete (multiple selectable):")" || return 1
    if test -z "$selected"
    then
      echo "No releases are selected." >&2
      return 0
    fi
    local IFS="$CH_LF"
    # shellcheck disable=SC2086
    set -- $selected
    unset IFS
  fi
  local what="releases"
  "$cleanup_tag" && what="releases and tags"
  gum confirm --default=no "Delete the $what: $*?" || { echo "Cancelled." >&2; return 0; }
  local opts=(--yes)
  "$cleanup_tag" && opts+=(--cleanup-tag)
  local tag
  for tag in "$@"
  do
    gh release delete "$tag" "${opts[@]}"
  done
}

# Generate all the skills that are generated from the state of this project.
#MISE env.MISE_BIN = "{{ mise_bin }}"
#MISE dir = "{{ cwd }}"
task_skills__gen() {
  "$MISE_BIN" run "skills:*:gen"
}

# Foo.
#MISE env.INVOCATION_PID = "{{ mise_pid }}"
#MISE depends = ["invocation:init"]
#MISE depends_post = ["invocation:cleanup"]
task_foo() {
  local dir
  dir="$(invocation_dir_path)" || return
  echo Foo
  # Write to a temporary name, then rename, so that a reader never sees a partial file.
  echo "Hello from foo" >"$dir"/foo.txt.tmp
  mv "$dir"/foo.txt.tmp "$dir"/foo.txt
}

# Bar.
#MISE env.INVOCATION_PID = "{{ mise_pid }}"
#MISE depends = ["invocation:init", "foo"]
#MISE depends_post = ["invocation:cleanup"]
task_bar() {
  local dir
  dir="$(invocation_dir_path)" || return
  echo Bar "$(cat "$dir"/foo.txt)"
}
