#!/usr/bin/env sh
set -- __LIB_STRING_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Each function below returns its result in the global variable REPLY, as its prefix "reply_" tells, so that the caller does not need a command substitution, which forks a subshell. Nothing is printed. Positions are counted from 1, as in AWK. With --mut-length, reply_patpos also returns the length of the match in the caller's $length, as AWK's match() sets RLENGTH.
# The functions are written in plain POSIX shell with `local`, and do not depend on other files, so that they can be copied one by one. Only reply_strsplit needs another function, reply_strgsub.
# REPLY is overwritten by the next call of any of these functions, by `read` without a variable name and so on. Use it right after the call, or copy it to another variable.

# Convert the lowercase letters of the arguments, joined with spaces, to uppercase. Only the ASCII letters are converted.
# Usage: reply_toupper string...
reply_toupper() {
  # Rather than going through the string character by character, which takes time proportional to the square of its length, split it at each letter with IFS and join the fields with the converted letter, as "$*" joins them with the first character of IFS. This does not work on Zsh, which does not split an unquoted variable.
  local s="$*"
  local pair from glob_was_enabled=false
  local IFS
  # Keep the fields from being expanded as file names.
  case "$-" in (*f*) ;; (*) glob_was_enabled=true; set -f;; esac
  for pair in aA bB cC dD eE fF gG hH iI jJ kK lL mM nN oO pP qQ rR sS tT uU vV wW xX yY zZ
  do
    from="${pair%?}"
    case "$s" in (*"$from"*) ;; (*) continue;; esac
    IFS="$from"
    # The trailing "." keeps the last field, which would be dropped if the string ended with the letter.
    # shellcheck disable=SC2086
    set -- $s.
    IFS="${pair#?}"
    s="$*"
    s="${s%.}"
  done
  "$glob_was_enabled" && set +f
  REPLY="$s"
}

# Convert the uppercase letters of the arguments, joined with spaces, to lowercase. Only the ASCII letters are converted.
# Usage: reply_tolower string...
reply_tolower() {
  # See reply_toupper for how this works.
  local s="$*"
  local pair from glob_was_enabled=false
  local IFS
  # Keep the fields from being expanded as file names.
  case "$-" in (*f*) ;; (*) glob_was_enabled=true; set -f;; esac
  for pair in Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm Nn Oo Pp Qq Rr Ss Tt Uu Vv Ww Xx Yy Zz
  do
    from="${pair%?}"
    case "$s" in (*"$from"*) ;; (*) continue;; esac
    IFS="$from"
    # The trailing "." keeps the last field, which would be dropped if the string ended with the letter.
    # shellcheck disable=SC2086
    set -- $s.
    IFS="${pair#?}"
    s="$*"
    s="${s%.}"
  done
  "$glob_was_enabled" && set +f
  REPLY="$s"
}

# Extract the substring of the given length that starts at the given position. Without the length, the substring extends to the end of the string.
# Usage: reply_substr string start [length]
reply_substr() {
  local s="$1"
  # Numbers of the characters to remove from the head and the tail.
  local head=$(($2-1))
  local tail=$((${#1}+1-$2-${3-${#1}}))
  test "$head" -lt 0 && head=0
  test "$tail" -lt 0 && tail=0
  test $((head+tail)) -ge ${#1} && REPLY= && return
  # Remove as many characters at a time as possible, as every removal copies the rest of the string. A much longer pattern would be slow to match in turn.
  local q16="????????????????"
  local q64="$q16$q16$q16$q16"
  local pattern
  for pattern in "$q64$q64$q64$q64" "$q16" "?"
  do
    while test "$head" -ge ${#pattern}
    do
      # shellcheck disable=SC2295 # Match it as a pattern.
      s="${s#$pattern}"
      head=$((head-${#pattern}))
    done
    while test "$tail" -ge ${#pattern}
    do
      # shellcheck disable=SC2295 # Match it as a pattern.
      s="${s%$pattern}"
      tail=$((tail-${#pattern}))
    done
  done
  REPLY="$s"
}

# Replace the first occurrence of the search string with the replacement. The string is left unchanged if the search string is empty or not found.
# Usage: reply_strsub string search replacement
reply_strsub() {
  local s="$1"
  local from="$2"
  test -z "$from" && REPLY="$s" && return
  local to="$3"
  # Quote the search string so that it is matched literally, not as a pattern.
  local left="${s%%"$from"*}"
  test "$left" = "$s" && REPLY="$s" && return
  REPLY="$left$to${s#*"$from"}"
}

# Replace every occurrence of the search string with the replacement. The string is left unchanged if the search string is empty or not found.
# Usage: reply_strgsub string search replacement
reply_strgsub() {
  local result=
  local s="$1"
  local from="$2"
  test -z "$from" && REPLY="$s" && return
  local to="$3"
  while test -n "$s"
  do
    # Quote the search string so that it is matched literally, not as a pattern.
    local left="${s%%"$from"*}"
    test "$left" = "$s" && result="$result$s" && break
    result="$result$left$to"
    s="${s#*"$from"}"
  done
  REPLY="$result"
}

# Replace the first match of the pattern with the replacement. The pattern is the one of `case`, with `*`, `?` and `[...]`; of the matches that start leftmost, the longest is replaced, as Bash's ${var/pattern/replacement} does. The replacement is taken literally. The string is left unchanged if the pattern is empty or does not match.
# Usage: reply_patsub string pattern replacement
reply_patsub() {
  local s="$1"
  local pat="$2"
  test -z "$pat" && REPLY="$s" && return
  local to="$3"
  case "$s" in (*$pat*) ;; (*) REPLY="$s"; return;; esac
  # Removing the longest suffix that starts with a match leaves the part before the leftmost match.
  # shellcheck disable=SC2295 # Match it as a pattern.
  local left="${s%%$pat*}"
  s="${s#"$left"}"
  # Removing the longest prefix that matches leaves the part after the longest match.
  # shellcheck disable=SC2295 # Match it as a pattern.
  REPLY="$left$to${s##$pat}"
}

# Replace every match of the pattern with the replacement. See reply_patsub for which matches are replaced. The string is left unchanged if the pattern is empty or does not match.
# Usage: reply_patgsub string pattern replacement
reply_patgsub() {
  local result=
  local s="$1"
  local pat="$2"
  test -z "$pat" && REPLY="$s" && return
  local to="$3"
  local left rest
  while test -n "$s"
  do
    # shellcheck disable=SC2254 # Match it as a pattern.
    case "$s" in (*$pat*) ;; (*) break;; esac
    # See reply_patsub for how the match is found.
    # shellcheck disable=SC2295 # Match it as a pattern.
    left="${s%%$pat*}"
    s="${s#"$left"}"
    # shellcheck disable=SC2295 # Match it as a pattern.
    rest="${s##$pat}"
    result="$result$left$to"
    if test "$rest" = "$s"
    then
      # The match is empty. Move past one character so that the loop ends.
      rest="${s#?}"
      result="$result${s%"$rest"}"
    fi
    s="$rest"
  done
  REPLY="$result$s"
}

# Get the position of the first occurrence of the search string, or 0 if the search string is empty or not found. The position is returned in REPLY.
# Usage: reply_strpos string search
reply_strpos() {
  local s="$1"
  local find="$2"
  REPLY=0
  test -z "$find" && return
  local left="${s%%"$find"*}"
  test "$left" = "$s" && return
  REPLY=$((${#left}+1))
}

# Get the position and the length of the first match of the pattern, as AWK's match() does. See reply_patsub for which match is taken. The position is returned in REPLY. With --mut-length, the length is returned in the caller's $length, which must be declared with `local length=`. Passing REPLY and $length to reply_substr extracts the match. If the pattern is empty or does not match, REPLY is 0, $length is -1 and the exit status is 1.
# Usage: reply_patpos [--mut-length] string pattern
reply_patpos() {
  local mut_length=false
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      # Also return the length of the match in the caller's $length, which must be declared, or -1 if nothing matches.
      (mut-length) mut_length=true;;
      ('?') return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  if "$mut_length"
  then
    : "${length?declare it with \`local length=\` before the call}"
    length=-1
  fi
  local s="$1"
  local pat="$2"
  REPLY=0
  test -z "$pat" && return 1
  # shellcheck disable=SC2254 # Match it as a pattern.
  case "$s" in (*$pat*) ;; (*) return 1;; esac
  # shellcheck disable=SC2295 # Match it as a pattern.
  local left="${s%%$pat*}"
  local rest="${s#"$left"}"
  # shellcheck disable=SC2295 # Match it as a pattern.
  rest="${rest##$pat}"
  REPLY=$((${#left}+1))
  if "$mut_length"
  then
    length=$((${#s}-${#left}-${#rest}))
  fi
}

# Get the number of characters in the string.
# Usage: reply_strlen string
reply_strlen() {
  REPLY="${#1}"
}

# Replace every occurrence of the separator with the delimiter, a space by default, so that the fields can be split by setting IFS to the delimiter.
# Usage: reply_strsplit [--delim=delimiter] string separator
reply_strsplit() {
  local delim=" "
  OPTIND=1; while getopts _-: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (delim|delimiter|result-delim|result-delimiter) delim="$OPTARG";;
      ('?') return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))
  reply_strgsub "$1" "$2" "$delim"
}

# Test the functions above. Run when this file is executed directly.
test_lib_string_sh() {
  if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
  . ./assert.sh
  cd "$3" || exit; shift 3 # /shpp:sources

  reply_toupper "aBc"
  assert_eq "$REPLY" "ABC"
  reply_tolower "AbC"
  assert_eq "$REPLY" "abc"
  reply_substr "123456789" 4 3
  assert_eq "$REPLY" "456"
  reply_strsub "foo bar baz bar" "bar" "xyz"
  assert_eq "$REPLY" "foo xyz baz bar"
  reply_strgsub "foo bar baz bar 123" "bar" "xyz"
  assert_eq "$REPLY" "foo xyz baz xyz 123"
  # The search string and the replacement are taken literally.
  reply_strsub "a*b?c a*b?c" "*b?" "[&]"
  assert_eq "$REPLY" "a[&]c a*b?c"
  reply_strgsub "a*b?c a*b?c" "*b?" "[&]"
  assert_eq "$REPLY" "a[&]c a[&]c"
  # The search string is matched as a pattern, and the longest of the leftmost matches is replaced. The replacement is taken literally.
  reply_patsub "a*b?c a*b?c" "*b?" "[&]"
  assert_eq "$REPLY" "[&]c"
  reply_patsub "a1b a2b" "a?b" "[&]"
  assert_eq "$REPLY" "[&] a2b"
  reply_patgsub "a1b a2b" "a?b" "[&]"
  assert_eq "$REPLY" "[&] [&]"
  reply_patgsub "a1b a2b" "[0-9]" "#"
  assert_eq "$REPLY" "a#b a#b"
  reply_strpos "peanut" "an"
  assert_eq "$REPLY" 3
  reply_strpos "peanut" "x"
  assert_eq "$REPLY" 0
  # The position and the length of the longest of the leftmost matches.
  local length=
  reply_patpos --mut-length "abc123def456" "[0-9]*[0-9]"
  assert_eq "$REPLY" 4
  assert_eq "$length" 9
  reply_substr "abc123def456" "$REPLY" "$length"
  assert_eq "$REPLY" "123def456"
  assert_false reply_patpos --mut-length "abc" "[0-9]"
  assert_eq "$REPLY" 0
  # "--" keeps "-1" from being taken as an option.
  assert_eq -- "$length" -1
  # Without --mut-length, $length is left as it is.
  length=foo
  reply_patpos "abc123" "[0-9]"
  assert_eq "$REPLY" 4
  assert_eq "$length" foo
  reply_strlen "apple"
  assert_eq "$REPLY" 5
  reply_strsplit "cul-de-sac" "-"
  assert_eq "$REPLY" "cul de sac"

  echo OK. >&2
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (string.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  test_lib_string_sh "$@"
fi
