#!/usr/bin/env sh
set -- __LIB_TEST_TESTS_STRING_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
. ../.lib/assert.sh
. ../.lib/string.sh
. ../.lib/misc.sh
cd "$3" || exit; shift 3 # /shpp:sources

test_string_case() {
  tolower "AbC:XyZ:123"
  assert_eq "$REPLY" "abc:xyz:123"
  toupper "AbC:XyZ:123"
  assert_eq "$REPLY" "ABC:XYZ:123"
}

test_string_substr() {
  substr "123456789" 4 3
  assert_eq "$REPLY" "456"
  substr "123456789" 4
  assert_eq "456789" "$REPLY"
  substr "123456789" 10
  assert_eq "" "$REPLY"
  # Long enough to be cut in blocks of every size from both ends.
  local s="0123456789abcdef"
  s="$s$s$s$s"
  s="$s$s$s$s$s$s$s$s"
  substr "${s}foo*bar$s$s" 513 7
  assert_eq "foo*bar" "$REPLY"
  substr "$s" 300 5
  assert_eq "bcdef" "$REPLY"
}

test_string_sub() {
  strsub "foo bar baz bar" "bar" "xyz"
  assert_eq "$REPLY" "foo xyz baz bar"
  strsub "foo" "" "bar"
  assert_eq "foo" "$REPLY"
}

test_string_gsub() {
  strgsub "foo bar baz bar 123" "bar" "xyz"
  assert_eq "$REPLY" "foo xyz baz xyz 123"
  strgsub "foo" "" "bar"
  assert_eq "foo" "$REPLY"
}

test_string_index() {
  strpos "peanut" "an"
  assert_eq -m df40914 "$REPLY" 3
  strpos "peanut" "XXX"
  assert_eq -m cfed5a9 "$REPLY" 0
  strpos "" ""
  assert_eq -m 8f518b3 "$REPLY" 0
  strpos "foo" ""
  assert_eq -m 741fa10 0 "$REPLY"
}

test_string_length() {
  strlen "apple"
  assert_eq 5 "$REPLY"
  strlen orange
  assert_eq 6 "$REPLY"
}

test_string_split() {
  strsplit "cul-de-sac" "-"
  assert_eq "cul de sac" "$REPLY"

  strsplit --result-delimiter="${CH_US}" "foo bar baz|hoge fuga |hare" "|"
  assert_eq "$REPLY" "foo bar baz${CH_US}hoge fuga ${CH_US}hare"
  local saved_ifs="$IFS"; local IFS="$CH_US"
  local arg
  for arg in $REPLY
  do
    echo c80fd85 "$arg"
  done
  IFS="$saved_ifs"
}

test_cmdbase_snake() {
  local result
  cmdbase_snake -v result "/home/foo/bin/some"
  assert_eq "some" "$result"
  cmdbase_snake -v result "/home/foo/bin/some_name"
  assert_eq "some_name" "$result"
  cmdbase_snake -v result "/home/foo/bin/some-name"
  assert_eq "some_name" "$result"
  assert_eq "some_name" "$(cmdbase_snake "/home/foo/bin/some-name.sh")"
}
