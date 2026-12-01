#!/usr/bin/env bash
set -- _BIN_CLAUDE_CONV_ARCHIVE_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
popd >/dev/null || exit

# Generate readable Markdown files from Claude chat conversation logs. Each input file is the JSON of one claude.ai conversation, holding `uuid`, `name`, `created_at`, `summary` and `chat_messages`.

# Print the YAML front matter. Reads `$id7`, `$name` and `$created_at`, which `claude_conv_gen` sets.
gen_markdown_frontmatter() { cat <<EOF
---
id: "$id7"
title: "$name - Claude"
tags: []
created_at: "$created_at"
---

EOF
}

# Print the body for `$file`: a link back to the conversation on claude.ai, the summary if any, and each message under a `# Human` or `# Assistant` heading.
gen_markdown() {
  echo "From: [$name - Claude](https://claude.ai/chat/$id)"
  jq -r '.summary // empty | select(. != "") | "\n" + .' <"$file"
  # With `tree=true`, `chat_messages` also holds branches left by edits and retries, so follow the parent links from `current_leaf_message_uuid` to get only the branch shown on screen. `text` blocks are output as they are. Results of a browser tool's `get_page_text` are output as a link to the page read, taken from the `Title:` and `URL:` lines at the top of the result, so a conversation started in Claude in Chrome shows the page it started from. Its name prefix depends on how the browser is connected, such as `mcp__claude-device__chrome_` or `mcp__claude-in-chrome__`, so only the end of the name is matched. Thinking and other tool blocks are skipped.
  jq -r '
    def page_link:
      [.content[]? | select(.type == "text") | .text | split("\n")[]] as $lines
      | ($lines | map(select(startswith("Title: ")))[0] // "" | .[7:]) as $title
      | ($lines | map(select(startswith("URL: ")))[0] // "" | .[5:]) as $url
      | "Page: [\($title)](\($url))";
    (.chat_messages | map({key: .uuid, value: .}) | from_entries) as $by_uuid
    | if .current_leaf_message_uuid then
        [.current_leaf_message_uuid | recurse($by_uuid[.].parent_message_uuid; $by_uuid[.] != null) | $by_uuid[.]] | reverse
      else
        .chat_messages | sort_by(.index)
      end
    | .[]
    | "",
      (if .sender == "human" then "# Human" else "# Assistant" end),
      "",
      ([.content[]
        | if .type == "text" then .text
          elif .type == "tool_result" and (.name // "" | endswith("get_page_text")) then page_link
          else empty
          end
      ] | join("\n\n"))
  ' <"$file"
}

# Convert each given conversation JSON file into `~/doc/<year>/<MMDD>-<id7>.md`, dated by the conversation's creation time in the local time zone. An existing file is overwritten.
claude_conv_gen() {
  local doc_dir="$HOME/doc"
  if test $# -eq 0
  then
    echo No file is specified. >&2
    return 1
  fi
  if ! test -d "$doc_dir"
  then
    echo 00e4557 >&2
    return 1
  fi
  local file
  for file in "$@"
  do
    local epoch year month day
    # `fromdateiso8601` only accepts `%Y-%m-%dT%H:%M:%SZ`, so drop fractional seconds and normalize a `+00:00` offset to `Z` first.
    epoch="$(jq -r '.created_at | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601' "$file")"
    # `strflocaltime` formats in the local time zone, unlike `strftime`, which formats in UTC.
    year="$(jq -rn --argjson t "$epoch" '$t | strflocaltime("%Y")')"
    month="$(jq -rn --argjson t "$epoch" '$t | strflocaltime("%m")')"
    day="$(jq -rn --argjson t "$epoch" '$t | strflocaltime("%d")')"
    mkdir -p "$doc_dir/$year"
    local id id7 name
    id="$(jq -r .uuid "$file")"
    id7="${id:0:7}"
    local out="$doc_dir/$year/$month$day-$id7.md"
    local base
    base="$(basename "$out")"
    # Print a list item linking to the output file, to paste into an index page. The link text is left empty for `+SYNC_TITLE` to fill in with the file's title.
    echo "* [](./$base)<!-- +SYNC_TITLE -->" >&2
    name="$(jq -r .name "$file")"
    # Remove “archived” marker.
    name="${name%[.。]}"
    name="${name#[*]}"
    name="${name#[ ]}"
    created_at="$(jq -r .created_at "$file")"
    {
      gen_markdown_frontmatter
      gen_markdown
    } >"$out"
  done
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 claude_conv_gen "$@"
fi
