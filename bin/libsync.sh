# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- _BIN_LIBSYNC_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# libsync - Library synchronization tool
#
# Manage external library files using git sparse checkout.
# Tracks fetched files and their source commits in .libsync.json.
#
# Usage:
#   libsync add <name> <repo> <path>...     Add a library (sparse checkout)
#     --branch=<branch>                       Branch to checkout (default: main)
#     --dest=<dir>                            Destination directory (default: .)
#   libsync pull <name>                     Update a library to latest commit
#   libsync diff <name>                     Show local changes vs fetched version
#   libsync add-path <name> <path>...       Add paths to a library (config only)
#   libsync remove-path <name> <path>...    Remove paths from a library (config only)
#   libsync list                            List all registered libraries

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
. ../.lib/datetime.sh
. ../.lib/commands.sh
cd "$3" || exit; shift 3 # /shpp:sources

CONFIG_FILE=".libsync.json"

# Succeeds if every file under the source path already exists with identical content under the destination directory.
files_identical() {
  local src="$1"
  local dest_dir="$2"
  (
    find "$src" -type f | while IFS= read -r file
    do
      cmp -s "$file" "$dest_dir/$file" || exit 1
    done
  )
}

get_lib_info() {
  local name="$1"
  local entry
  entry="$(
    jq --exit-status --arg name "$name" '.libraries[] | select(.name == $name)' \
    <"$CONFIG_FILE"
  )" || {
    echo "Error: library \"$name\" not found." >&2
    return 1
  }
  repo="$(printf '%s' "$entry" | jq -r '.repo')"
  branch="$(printf '%s' "$entry" | jq -r '.branch')"
  dest="$(printf '%s' "$entry" | jq -r '.dest')"
  paths_json="$(printf '%s' "$entry" | jq '.paths')"
  commit="$(printf '%s' "$entry" | jq -r '.commit')"
}

default_conf_name() {
  local count
  count="$(jq '.libraries | length' <"$CONFIG_FILE")"
  if test "$count" -eq 0
  then
    echo "Error: no libraries configured." >&2
    return 1
  fi
  if test "$count" -ne 1
  then
    echo "Error: multiple libraries configured. Please specify a library name." >&2
    return 1
  fi
  local name
  name="$(jq -r '.libraries[0].name' <"$CONFIG_FILE")"
  echo "Using default library: $name" >&2
  printf '%s' "$name"
}

cmd_clone() {
  local repo
  local branch="main"
  local dest="."
  local paths_json
  local commit
  local prev_commit=""

  local pull=false
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (branch) branch="$OPTARG";;
      (dest) dest="$OPTARG";;
      (pull) pull=true;;
      (*) echo "Unexpected option: $OPT" >&2; exit 1;;
    esac
  done
  shift $((OPTIND-1))

  local name

  if "$pull"
  then
    if test $# -gt 0
    then
      name="$1"
    else
      name="$(default_conf_name)"
    fi

    # Pull mode: read config from JSON
    get_lib_info "$name"
    prev_commit="$commit"
    # Convert JSON array to positional parameters
    local IFS="$CH_LF"
    # shellcheck disable=SC2046
    set -- $(printf '%s' "$paths_json" | jq -r '.[]')
  else
    name="$1"
    shift

    # Clone mode: use command line arguments
    repo="$1"
    shift
    # Check if already exists
    if jq --exit-status --arg name "$name" '.libraries[] | select(.name == $name)' <"$CONFIG_FILE" >/dev/null 2>&1
    then
      echo "Error: library \"$name\" already exists." >&2
      return 1
    fi
    paths_json="$(printf '%s\n' "$@" | jq --raw-input . | jq --slurp .)"
  fi

  local dest_path
  dest_path="$(canon_path "$dest")"

  # Clone with sparse checkout
  work_dir="$TEMP_DIR"/work-$$
  git clone --filter=blob:none --sparse "$repo" "$work_dir"
  push_dir "$work_dir"

  # Set sparse-checkout patterns
  local IFS="$CH_LF"
  # shellcheck disable=SC2046
  git sparse-checkout set --no-cone $(printf "/%s\n" "$@")

  local commit timestamp
  commit="$(git rev-parse HEAD)"
  timestamp="$(datetime_iso_now)"

  # Copy files
  local copied=false
  mkdir -p "$dest_path"
  for path in "$@"
  do
    # Skip an empty path.
    test -z "$path" && continue
    # Skip a path that starts with `/`.
    case "$path" in
      (/*) continue;;
    esac
    # Only needed to decide whether to touch the config when the commit is unchanged
    if "$pull" && test "$commit" = "$prev_commit" && ! "$copied" && ! files_identical "./$path" "$dest_path"
    then
      copied=true
    fi
    find "./$path" \
    | tar -T - -cf - \
    | tar -C "$dest_path" -xf -
  done

  pop_dir

  if test -n "$(git status --porcelain)"
  then
    # Record/update metadata
    if "$pull" && test "$commit" = "$prev_commit" && ! "$copied"
    then
      echo "$name is already at commit $(echo "$commit" | sed -E -e 's/^(.......).*/\1/'); config not updated."
    elif "$pull"
    then
      # Update existing entry
      jq \
        --arg name "$name" \
        --arg commit "$commit" \
        --arg fetched_at "$timestamp" \
        '
          (.libraries[] | select(.name == $name)) |= . + {
            commit: $commit,
            fetched_at: $fetched_at
          }
        ' "$CONFIG_FILE" \
      > "$CONFIG_FILE.tmp"
      mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
      echo "Updated $name (commit: $(echo "$commit" | sed -E -e 's/^(.......).*/\1/'))"
    else
      # Add new entry
      local new_entry
      new_entry="$(jq -n \
        --arg name "$name" \
        --arg repo "$repo" \
        --argjson paths "$paths_json" \
        --arg dest "$dest" \
        --arg branch "$branch" \
        --arg commit "$commit" \
        --arg fetched_at "$timestamp" \
        '
          {
            name: $name,
            repo: $repo,
            paths: $paths,
            dest: $dest,
            branch: $branch,
            commit: $commit,
            fetched_at: $fetched_at
          }
        '
      )"
      jq --argjson entry "$new_entry" '.libraries += [$entry]' "$CONFIG_FILE" > "$CONFIG_FILE.tmp"
      mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
      echo "Added $name (commit: $(echo "$commit" | sed -E -e 's/^(.......).*/\1/'))"
    fi
  else
    echo "Nothing changed." >&2
  fi

  rm -rf "$work_dir"
}

cmd_diff() {
  local repo
  local branch="main"
  local dest="."
  local paths_json
  local commit

  local name
  if test $# -gt 0
  then
    name="$1"
    shift
  else
    name="$(default_conf_name)"
  fi
  get_lib_info "$name"

  # Convert JSON array to positional parameters
  local IFS="$CH_LF"
  # shellcheck disable=SC2046
  set -- $(printf '%s' "$paths_json" | jq -r '.[]')

  local dest_path
  dest_path="$(canon_path "$dest")"

  # Copy local files to temp directory
  local ours_dir="$TEMP_DIR"/local-$$
  mkdir -p "$ours_dir"
  push_dir "$dest_path"
  local path
  for path in "$@"
  do
    find "./$path" \
    | tar -T - -cf - \
    | tar -C "$ours_dir" -xf -
  done
  pop_dir
  # Clone and checkout the recorded commit
  local orig_dir
  orig_dir="$TEMP_DIR"/orig-$$
  git clone --filter=blob:none --sparse "$repo" "$orig_dir"
  push_dir "$orig_dir"
  git checkout "$commit"
  local IFS="$CH_LF"
  # shellcheck disable=SC2046
  git sparse-checkout set --no-cone $(printf "/%s\n" "$@")
  pop_dir

  # Generate diff (original -> local) for each path
  push_dir "$TEMP_DIR"
  for path in "$@"
  do
    test -e "$ours_dir/$path" || continue
    test -L "$ours_dir/$path" && continue
    diff -uN "$(basename "$orig_dir")/$path" "$(basename "$ours_dir")/$path" || true
  done
  pop_dir

  rm -rf "$ours_dir" "$orig_dir"
}

cmd_add_path() {
  local name
  if test $# -gt 0
  then
    name="$1"
    shift
  else
    name="$(default_conf_name)"
  fi

  # Check if library exists
  if ! jq --exit-status --arg name "$name" '.libraries[] | select(.name == $name)' <"$CONFIG_FILE" >/dev/null 2>&1
  then
    echo "Error: library \"$name\" not found." >&2
    return 1
  fi

  # Add paths to the library
  local paths_to_add
  paths_to_add="$(printf '%s\n' "$@" | jq --raw-input . | jq --slurp .)"
  jq --arg name "$name" --argjson paths "$paths_to_add" \
    '(.libraries[] | select(.name == $name) | .paths) += $paths | .libraries[] |= (.paths |= unique)' \
    "$CONFIG_FILE" > "$CONFIG_FILE.tmp"
  mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
  echo "Added paths to $name: $*"
}

cmd_remove_path() {
  local name
  if test $# -gt 0
  then
    name="$1"
    shift
  else
    name="$(default_conf_name)"
  fi

  # Check if library exists
  if ! jq --exit-status --arg name "$name" '.libraries[] | select(.name == $name)' <"$CONFIG_FILE" >/dev/null 2>&1
  then
    echo "Error: library \"$name\" not found." >&2
    return 1
  fi

  # Remove paths from the library
  local paths_to_remove
  paths_to_remove="$(printf '%s\n' "$@" | jq --raw-input . | jq --slurp .)"
  jq --arg name "$name" --argjson paths "$paths_to_remove" \
    '(.libraries[] | select(.name == $name) | .paths) -= $paths' \
    "$CONFIG_FILE" > "$CONFIG_FILE.tmp"
  mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
  echo "Removed paths from $name: $*"
}

cmd_list() {
  jq -r '.libraries[]? | "\(.name) (\(.commit[0:7])) -> \(.dest)"' "$CONFIG_FILE"
}

help_9a49745() {
  echo "Usage: libsync {add|pull|diff|add-path|remove-path|list}"
}

ensure_config() {
  test -f "$CONFIG_FILE" || jq -n '{}' >"$CONFIG_FILE"
}

libsync() {
  init_temp_dir
  case "$1" in
    (add|clone) shift; ensure_config; cmd_clone "$@";;
    (update|pull) shift; ensure_config; cmd_clone --pull "$@";;
    (diff) shift; ensure_config; cmd_diff "$@";;
    (add-path) shift; ensure_config; cmd_add_path "$@";;
    (remove-path) shift; ensure_config; cmd_remove_path "$@";;
    (list) shift; ensure_config; cmd_list;;
    (help)
      help_9a49745
      return 0
      ;;
    (*)
      help_9a49745
      return 1
      ;;
  esac
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (libsync.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  libsync "$@"
fi
