#!/usr/bin/env bash
set -- _BIN_RELEASE_CREATE_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# [--dry-run] [--minor|--major] Release HEAD as a new version: tag it with the next version after the latest tag of the form vMAJOR.MINOR.PATCH, incrementing the patch number, or the minor or major number with the option, and push the current branch and the tag to origin, which runs the release workflow. --dry-run prints the git commands instead of running them.
release_create() {
  local part=patch
  local dry_run_prefix=
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (dry-run) dry_run_prefix="echo Would run:";;
      (minor|major) part="$OPT";;
      (*) echo "Unexpected option: $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  local branch
  if ! branch="$(git symbolic-ref --quiet --short HEAD)"
  then
    echo "HEAD is detached. Check out a branch first." >&2
    return 1
  fi
  local tag
  tag="$(git tag --points-at HEAD --list 'v[0-9]*.[0-9]*.[0-9]*' | head -n 1)"
  if test -n "$tag"
  then
    echo "HEAD is already tagged with $tag." >&2
    return 1
  fi
  local latest
  latest="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1)"
  if test -z "$latest"
  then
    echo "No tag of the form vMAJOR.MINOR.PATCH is found." >&2
    return 1
  fi
  local major minor patch
  IFS=. read -r major minor patch <<<"${latest#v}"
  case "$part" in
    (major) major=$((major + 1)); minor=0; patch=0;;
    (minor) minor=$((minor + 1)); patch=0;;
    (patch) patch=$((patch + 1));;
  esac
  local next="v$major.$minor.$patch"
  echo "Tagging HEAD with $next (the latest tag is $latest) and pushing $branch and $next to origin." >&2
  $dry_run_prefix git tag "$next" 1>&2
  $dry_run_prefix git push origin "$branch" "$next" 1>&2
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 release_create "$@"
fi
