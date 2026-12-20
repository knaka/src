#!/usr/bin/env sh
set -- _19d67cd "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
. ../.lib/collection.sh
. ../.lib/assert.sh
cd "$3" || exit; shift 3 # /shpp:sources

test_mut_vec() {
  local vec=
  mut_vec_new
  vec_is_empty
  mut_vec_new bar foo baz "aaa${CH_LF}aaa"
  assert_eq -m cf176bb "$vec" "bar${CH_US}foo${CH_US}baz${CH_US}aaa${CH_LF}aaa${CH_US}"
  reply_vec_head "$vec"
  assert_eq -m 7a41c2e "$REPLY" bar
  reply_vec_tail "$vec"
  assert_eq -m 3e9d0b4 "$REPLY" "foo${CH_US}baz${CH_US}aaa${CH_LF}aaa${CH_US}"
  # Go through the items with reply_vec_head and reply_vec_tail, which take the separator from the vector.
  local rest="a,b,c," items=
  while reply_vec_head "$rest"
  do
    items="$items<$REPLY>"
    reply_vec_tail "$rest"
    rest="$REPLY"
  done
  assert_eq -m b5c81f6 "$items" "<a><b><c>"
  assert_false reply_vec_head ""
  assert_false reply_vec_tail ""
  # Without the argument, the functions read $vec. An empty argument is an empty vector, even if $vec is not empty.
  reply_vec_head
  assert_eq -m 9c2e4f1 "$REPLY" bar
  reply_vec_tail
  assert_eq -m 4b7d0a6 "$REPLY" "foo${CH_US}baz${CH_US}aaa${CH_LF}aaa${CH_US}"
  reply_vec_separator
  assert_eq -m e81c3d5 "$REPLY" "$CH_US"
  assert_false vec_is_empty
  vec_is_empty ""
  assert_false vec_is_empty "a,"
  # The index is counted from 1.
  reply_vec_at 1
  assert_eq -m 2f8a6c3 "$REPLY" bar
  reply_vec_at 4
  assert_eq -m 6d1e9b7 "$REPLY" "aaa${CH_LF}aaa"
  assert_false reply_vec_at 5
  assert_false reply_vec_at 0
  assert_false reply_vec_at 01
  assert_false reply_vec_at x
  reply_vec_at "a,,c," 2
  assert_eq -m c4a07e2 "$REPLY" ""
  reply_vec_at "a,,c," 3
  assert_eq -m 85b3f1d "$REPLY" c
  assert_false reply_vec_at "" 1
  mut_vec_sort
  mut_vec_add "baz" "baz"
  assert_eq -m 0644d0e "$vec" "aaa${CH_LF}aaa${CH_US}bar${CH_US}baz${CH_US}foo${CH_US}baz${CH_US}baz${CH_US}"
  items=
  _() { items="$items<$1>"; }
  vec_each _
  assert_eq -m 8e3b5d1 "$items" "<aaa${CH_LF}aaa><bar><baz><foo><baz><baz>"
}

test_mut_map() {
  local map=
  mut_map_new k1 v1 k2 v2
  assert_eq -m 5da95c1 "$map" "k1${CH_US}v1${CH_US}k2${CH_US}v2${CH_US}"
  local map_value=
  mut_map_value_get k2
  assert_eq -m 61847bb "$map_value" v2
  assert_eq -m ff2b908 "$(map_value_get k2)" v2
  assert_false mut_map_value_get none
  # Putting a value for an existing key replaces it and moves the entry to the end.
  mut_map_put k1 V1
  assert_eq -m 2d876bd "$map" "k2${CH_US}v2${CH_US}k1${CH_US}V1${CH_US}"
  local map_keys=
  mut_map_keys_get
  assert_eq -m dcc73ed "$map_keys" "k2${CH_US}k1${CH_US}"
  mut_map_new
  mut_map_keys_get
  assert_eq -m b02b547 "$map_keys" ""
  # The separator can be changed.
  mut_map_new -s "#"
  mut_map_put -s "#" key "value with spaces"
  mut_map_put -s "#" bar BAR
  assert_eq -m db9fc28 "$map" "key#value with spaces#bar#BAR#"
  assert_eq -m 90d74d3 "value with spaces" "$(map_value_get -s "#" key)"
  assert_eq -m 30f1e07 "key#bar#" "$(map_keys_get -s "#")"
  # A map given as the argument is used instead of $map.
  local other="x${CH_US}X${CH_US}y${CH_US}Y${CH_US}"
  mut_map_value_get "$other" y
  assert_eq -m 7c3b9e1 "$map_value" Y
  reply_map_value "$other" x
  assert_eq -m a5d2f08 "$REPLY" X
  assert_false reply_map_value "$other" key
  mut_map_keys_get "$other"
  assert_eq -m 1e6f4c9 "$map_keys" "x${CH_US}y${CH_US}"
  reply_map_keys "$other"
  assert_eq -m d9a7b32 "$REPLY" "x${CH_US}y${CH_US}"
  # An empty argument is an empty map.
  assert_false mut_map_value_get "" key
  reply_map_keys ""
  assert_eq -m 4f8e1a6 "$REPLY" ""
}
