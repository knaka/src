#!/usr/bin/env bash
# vim: set filetype=bash tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=bash
set -- __MISE_TASKS_FUNCS_ZIP_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

#MISE description="[--output-dir=DIR] files... Export each shell function task file as standalone file tasks and zip them into DIR/mise-<basename without extension>.zip, to be included with \"zip::<url>\" in [task_config] includes. DIR defaults to ./dist."
#MISE dir = "{{cwd}}"

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
appdir_8e2f1c4="$PWD"
popd >/dev/null || exit

zip_funcs() {
  local output_dir=./dist
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (output-dir) output_dir="$OPTARG";;
      (*) echo "Unexpected option: $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  if test $# -eq 0
  then
    echo "No task files are given." >&2
    return 1
  fi
  mkdir -p "$output_dir"
  output_dir="$(cd "$output_dir" && pwd -P)"
  local work_dir
  work_dir="$(mktemp -d)"
  # shellcheck disable=SC2064 # Expand now: work_dir is local.
  trap "rm -rf '$work_dir'" EXIT
  local file name zip_path
  for file in "$@"
  do
    case "$file" in
      (/*) ;;
      (*) file="$PWD/$file";;
    esac
    name="${file##*/}"
    # Keep the extension as a suffix, e.g. tasks-docker.bash becomes mise-tasks-docker-bash.
    case "$name" in
      (?*.*) name="${name%.*}-${name##*.}";;
    esac
    name="mise-$name"
    bash "$appdir_8e2f1c4"/export.bash --output-dir="$work_dir/$name" "$file"
    zip_path="$output_dir/$name.zip"
    rm -f "$zip_path"
    # The root of the zip is the root of the task directory: appenv/ensure.sh becomes appenv:ensure.
    (cd "$work_dir/$name" && zip --quiet --recurse-paths --strip-extra "$zip_path" .)
    echo "Zipped: $zip_path" >&2
  done
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  zip_funcs "$@"
fi
