#!/usr/bin/env bash
set -- __MISE_TASKS_RELEASES_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../bin/release-create.bash
popd >/dev/null || exit

# [--dry-run] [--minor|--major] Release HEAD as a new version: tag it with the next version after the latest tag of the form vMAJOR.MINOR.PATCH, incrementing the patch number, or the minor or major number with the option, and push the current branch and the tag to origin, which runs the release workflow. --dry-run prints the git commands instead of running them.
task_release__create() {
  release_create "$@"
}

# [--cleanup-tag] [tags...] Delete the GitHub releases of the tags, e.g. v0.9.1, after a confirmation. If no tag is given, choose the releases from a list. --cleanup-tag also deletes the tags on GitHub.
#MISE tools.gum = "2.0.2"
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
