#!/usr/bin/env bash
set -- _BIN_LIST_MIME_EXTENSIONS_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
popd >/dev/null || exit

list_mime_extensions() {
  local file
  for file in \
    /usr/share/mime/packages/freedesktop.org.xml \
    /opt/homebrew/Cellar/shared-mime-info/*/share/shared-mime-info/packages/freedesktop.org.xml \
    SENTINEL
  do
    test "$file" = "SENTINEL" && echo "shared-mime-info not found." >&2 && return 1
    test -r "$file" || continue
    break
  done
  # Types that file(1) reports but shared-mime-info lacks, under the names file(1) uses.
  echo "text/x-script.python py"
  echo "text/x-shellscript sh"
  echo "text/x-c++ cpp"
  echo "text/x-php php"
  echo "text/x-objective-c m"
  echo "text/x-lisp lisp"
  # Print `<MIME type> <ext>...` for each type, and for each of its aliases, that has at least one `*.<ext>` glob. An element that appears once is parsed as a map rather than an array, so `[] + (... // [])` makes it an array either way. Lines are filtered at the end, by requiring a space, because yq's `[...]` yields an empty array even for an empty input, so a type dropped by an earlier `select` would still come out as an empty line.
  # shellcheck disable=SC2016
  yq --input-format xml --output-format yaml '
    .mime-info.mime-type[]
    | ([] + (.glob // []) | map(.["+@pattern"] | select(test("^\*\.[^*?\[\]]+$")) | sub("^\*\."; ""))) as $exts
    | ([.["+@type"]] + ([] + (.alias // []) | map(.["+@type"])))[]
    | [.] + $exts | join(" ")
    | select(test(" "))
  ' "$file"
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 list_mime_extensions "$@"
fi
