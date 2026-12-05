#!/usr/bin/env sh
set -- __MISE_TASKS_FUNCS_BIND_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

#MISE description="[--with-conventional] [files...] Bind shell function tasks as TOML tasks, regenerating them from scratch. If no files are given, the task files at the conventional locations are processed. --with-conventional processes them together with the given files."
#MISE dir = "{{cwd}}"

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
script_path_0cde3cc="$PWD"/.assets/extract-task-info.awk
cd "$3" || exit; shift 3 # /shpp:sources

# Parse shell task files and extract task/subcmd information with their metadata.
# Outputs lines in format: "<type> <name> <func_name> <basename> <body>"
extract_task_info() {
  test $# = 0 && return 0
  if test -r "$script_path_0cde3cc"
  then
    awk -f "$script_path_0cde3cc" "$@"
  else
    # shellcheck disable=SC2016
    local scr='function reset_vars() {desc = "";delete mise_hdrs;mise_hdrs_count = 0;is_task = 0;task_name = "";}BEGIN {reset_vars();}FNR == 1 {delete file_hdrs;file_hdrs_count = 0;}FNR == 1 && /^#!/ {next;}/^#TASK($| +)/ {is_task = 1;if (/^.* name=/) {_ = $0;sub(/^.* name=/, "", _);sub(/ +.*$/, "", _);task_name = _;}if (/^.* desc=/) {_ = $0;sub(/^.* desc="/, "", _);sub(/".*$/, "", _);desc = _;}next;}/^#MISE_ALL / {_ = $0;sub(/^#MISE_ALL +/, "", _);file_hdrs[file_hdrs_count++] = _;next;}/^#MISE / || /^# *\[MISE\] / {_ = $0;gsub(/^#MISE +/, "", _);gsub(/^# *\[MISE\] +/, "", _);mise_hdrs[mise_hdrs_count++] = _;next;}/^#/ {if (desc == "") {_ = $0;gsub(/^#+[ ]*/, "", _);desc = _;}next;}(is_task && /^[[:alnum:]_-].*\(\)/) || /^(task_|task-|subcmd_)[[:alnum:]_-].*\(\)/ {_ = $0;sub(/\(\).*$/, "", _);func_name = _;if (is_task) {type = "task";if (! task_name) {_ = func_name;gsub(/(__|--)/, ":", _);task_name = _;}} else {_ = func_name;sub(/[_-].*$/, "", _);type = _;_ = func_name;sub(/^[^_-]+[_-]/, "", _);gsub(/(__|--)/, ":", _);task_name = _;}_ = FILENAME;sub(/^.*\//, "", _);base = _;print type " " task_name " " func_name " " base " " desc;for (i = 0; i < file_hdrs_count; i++) {print "mise " task_name " " func_name " " base " " file_hdrs[i];}for (i = 0; i < mise_hdrs_count; i++) {type = "mise";print type " " task_name " " func_name " " base " " mise_hdrs[i];}reset_vars();next;}{reset_vars();}END {print "nop - - - -";}' #EMBED: ./.assets/extract-task-info.awk
    awk "$scr" "$@"
  fi
}

sh_task() { cat <<EOF
[tasks."$name"]
description='''$body'''
run='''
#!/usr/bin/env sh
# $TASKS_DIR/$base:$func_name
set -- "\$PWD" "\$@"
cd $TASKS_DIR_ARG || exit 1
set -- _SCRDIR "\$PWD" "\$@"
. ./"$base"
shift 2
cd "\$1" || exit 1
shift
set -o nounset -o errexit
${func_name} "\$@"
'''
EOF
}

bash_task() { cat <<EOF
[tasks."$name"]
description='''$body'''
run='''
#!/usr/bin/env bash
# $TASKS_DIR/$base:$func_name
pushd $TASKS_DIR_ARG >/dev/null || exit 1
. ./"$base"
popd >/dev/null || exit 1
set -o nounset -o errexit -o pipefail
TAIL_DEPTH=1 ${func_name} "\$@"
'''
EOF
}

# Read task info from stdin and print TOML task definitions.
# Handles "task"/"subcmd" types by setting description and run script,
# and "mise" type by merging additional mise configuration headers.
generate_tasks() {
  local type name func_name base body
  while read -r type name func_name base body
  do
    case "$type" in
      (task|subcmd)
        echo
        case "$base" in
          (*.sh) sh_task;;
          (*.bash) bash_task;;
        esac
        ;;
      (mise)
        echo "$body"
        ;;
      (nop)
        ;;
      (*)
        exit 1
    esac
  done
}

is_mise_project_dir() {
  local dir=.
  test $# -gt 0 && dir="$1"
  # Configuration | mise-en-place https://mise.jdx.dev/configuration.html
     test -r "$dir"/mise.local.toml \
  || test -r "$dir"/mise.toml \
  || test -r "$dir"/.mise.toml \
  || test -r "$dir"/mise/config.toml \
  || test -d "$dir"/mise/conf.d \
  || test -r "$dir"/.mise/config.toml \
  || test -d "$dir"/.mise/conf.d \
  || test -r "$dir"/.config/mise.toml \
  || test -r "$dir"/.config/mise/config.toml \
  || test -d "$dir"/.config/mise/conf.d \
  #nop
}

# Change the working directory to the root of the mise project that contains it.
cd_mise_project_root() {
  while ! is_mise_project_dir "$PWD"
  do
    cd ..
    if test "$PWD" = "$OLDPWD"
    then
      echo Reached to the root. >&2
      return 1
    fi
  done
}

# Usage: for_each_task_file [--with-conventional] <callback> [files...]
# Call "<callback> <file>" for each of the given shell function task files, then, if none is given or --with-conventional is, for each readable one found at the conventional locations of the mise project rooted at the working directory, skipping those already given. <file> is passed as an absolute path; relative paths are resolved against the working directory. A given file that is not readable is an error. Stops at the first failing callback.
for_each_task_file() {
  local with_conventional=false
  if test "$1" = --with-conventional
  then
    with_conventional=true
    shift
  fi
  local callback="$1"
  shift
  test $# -eq 0 && with_conventional=true
  local nl='
'
  # The given files, each between newlines, to skip them at the conventional locations.
  local given="$nl"
  local file
  for file in "$@"
  do
    case "$file" in
      (/*) ;;
      (*) file="$PWD/$file";;
    esac
    if ! test -r "$file"
    then
      echo "Cannot read the task file: $file" >&2
      return 1
    fi
    "$callback" "$file" || return
    given="$given$file$nl"
  done
  "$with_conventional" || return 0
  for file in \
    "$PWD"/mise-tasks.sh \
    "$PWD"/mise-tasks-*.sh \
    "$PWD"/mise-tasks.bash \
    "$PWD"/mise-tasks-*.bash \
    "$PWD"/.mise-tasks.sh \
    "$PWD"/.mise-tasks-*.sh \
    "$PWD"/.mise-tasks.bash \
    "$PWD"/.mise-tasks-*.bash \
    "$PWD"/mise/tasks.sh \
    "$PWD"/mise/tasks-*.sh \
    "$PWD"/mise/tasks.bash \
    "$PWD"/mise/tasks-*.bash \
    "$PWD"/.mise/tasks.sh \
    "$PWD"/.mise/tasks-*.sh \
    "$PWD"/.mise/tasks.bash \
    "$PWD"/.mise/tasks-*.bash \
    "$PWD"/.config/mise/tasks.sh \
    "$PWD"/.config/mise/tasks-*.sh \
    "$PWD"/.config/mise/tasks.bash \
    "$PWD"/.config/mise/tasks-*.bash \
    #nop
  do
    test -r "$file" || continue
    case "$given" in
      (*"$nl$file$nl"*) continue;;
    esac
    "$callback" "$file" || return
  done
}

# The marker written at the top of every binding file. Files carrying it are removed before regeneration.
bind_marker_7d3b9e1="# Generated by funcs:bind: TOML tasks that call the shell function tasks. DO NOT EDIT."

# Write the TOML task definitions for the shell function task file "$1" into its own binding file in ./.mise/conf.d. The file is named after the path of the task file relative to the project root, e.g. .mise/tasks-docker.bash becomes _bind-mise-tasks-docker-bash.toml.
bind_task_file() {
  local file="$1"
  # The directory of the task file, relative to the project root if the file is in the project, or absolute otherwise, and the argument with which the bound task changes to it.
  local TASKS_DIR TASKS_DIR_ARG
  # Normalize the directory, so that a path such as $PWD/../other is seen to be outside the project.
  TASKS_DIR="$(cd "${file%/*}" && pwd)" || return 1
  file="$TASKS_DIR/${file##*/}"
  case "$TASKS_DIR/" in
    ("$PWD"/*)
      TASKS_DIR="${TASKS_DIR#"$PWD"}"
      TASKS_DIR="${TASKS_DIR#/}"
      TASKS_DIR="${TASKS_DIR:-.}"
      TASKS_DIR_ARG="\"\$MISE_PROJECT_ROOT\"/\"$TASKS_DIR\""
      ;;
    (*)
      TASKS_DIR_ARG="\"$TASKS_DIR\""
      ;;
  esac
  local toml
  toml="$(extract_task_info "$file" | generate_tasks)" || return 1
  test -n "$toml" || return 0
  local stem
  stem="$(printf '%s' "${file#"$PWD/"}" | tr '/.' '--' | sed -e 's/^-*//')"
  local out=./.mise/conf.d/_bind-"$stem".toml
  if test -e "$out"
  then
    echo "Error: $out is written by another task file as well." >&2
    return 1
  fi
  printf '%s\n%s\n' "$bind_marker_7d3b9e1" "$toml" >"$out"
}

bind_funcs() {
  local with_conventional=
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (with-conventional) with_conventional=--with-conventional;;
      (*) echo "Unexpected option: $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  cd_mise_project_root || return 1
  mkdir -p ./.mise/conf.d
  # Regenerate from scratch: remove every binding file generated previously.
  local old
  for old in ./.mise/conf.d/*.toml
  do
    test -f "$old" || continue
    test "$(head -n 1 "$old")" = "$bind_marker_7d3b9e1" || continue
    rm -f "$old"
  done
  # shellcheck disable=SC2086 # Expand to nothing when the option is not given.
  for_each_task_file $with_conventional bind_task_file "$@"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (bind.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  bind_funcs "$@"
fi
