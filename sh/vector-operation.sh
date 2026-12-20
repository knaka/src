#!/usr/bin/env sh
set -- _ea0c7bb "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

# A trial of a value type written with reply_ functions.
# A two-dimensional vector of integers is a string of its coordinates joined with a comma, such as "200,300". The functions take vectors as arguments and return a new vector or a number in REPLY, leaving the arguments as they are, so that they read like the operators of a value type. Only mut_vector_add changes the caller's $vector in place, as "+=" does.

# Test if the argument is an integer without a leading zero, which $((...)) would read as octal.
vector_is_int_5e1f0a3() {
  case "${1#-}" in
    (""|*[!0-9]*|0?*) return 1;;
  esac
}

# Make a vector of the coordinates.
# Usage: reply_vector_new x y
reply_vector_new() {
  if ! vector_is_int_5e1f0a3 "${1-}" || ! vector_is_int_5e1f0a3 "${2-}"
  then
    echo "invalid coordinates: ${1-} ${2-}" >&2
    return 1
  fi
  REPLY="$1,$2"
}

# Get the x coordinate of the vector.
# Usage: reply_vector_x vector
reply_vector_x() {
  REPLY="${1%%,*}"
}

# Get the y coordinate of the vector.
# Usage: reply_vector_y vector
reply_vector_y() {
  REPLY="${1#*,}"
}

# Add the two vectors.
# Usage: reply_vector_add vector vector
reply_vector_add() {
  local ax ay
  reply_vector_x "$1"; ax="$REPLY"
  reply_vector_y "$1"; ay="$REPLY"
  reply_vector_x "$2"
  local x=$((ax+REPLY))
  reply_vector_y "$2"
  local y=$((ay+REPLY))
  REPLY="$x,$y"
}

# Subtract the second vector from the first.
# Usage: reply_vector_sub vector vector
reply_vector_sub() {
  local ax ay
  reply_vector_x "$1"; ax="$REPLY"
  reply_vector_y "$1"; ay="$REPLY"
  reply_vector_x "$2"
  local x=$((ax-REPLY))
  reply_vector_y "$2"
  local y=$((ay-REPLY))
  REPLY="$x,$y"
}

# Multiply the vector by the integer.
# Usage: reply_vector_scale vector integer
reply_vector_scale() {
  local k="$2"
  reply_vector_x "$1"
  local x=$((REPLY*k))
  reply_vector_y "$1"
  local y=$((REPLY*k))
  REPLY="$x,$y"
}

# Get the dot product of the two vectors, a number.
# Usage: reply_vector_dot vector vector
reply_vector_dot() {
  local ax ay
  reply_vector_x "$1"; ax="$REPLY"
  reply_vector_y "$1"; ay="$REPLY"
  reply_vector_x "$2"
  local product=$((ax*REPLY))
  reply_vector_y "$2"
  REPLY=$((product+ay*REPLY))
}

# Add the vector to the caller's $vector in place.
# Usage: mut_vector_add vector
mut_vector_add() {
  local v="${vector:?$MSG_MUT_VAR_EMPTY}"
  reply_vector_add "$v" "$1"
  vector="$REPLY"
}

do_vector_operation() {
  local a b c
  reply_vector_new 200 300; a="$REPLY"
  reply_vector_new 10 -20; b="$REPLY"

  reply_vector_add "$a" "$b"; c="$REPLY"
  echo "$a + $b = $c"
  reply_vector_x "$c"
  echo "  x: $REPLY"
  reply_vector_y "$c"
  echo "  y: $REPLY"
  reply_vector_sub "$a" "$b"
  echo "$a - $b = $REPLY"
  reply_vector_scale "$b" 3
  echo "$b * 3 = $REPLY"
  reply_vector_dot "$a" "$b"
  echo "$a . $b = $REPLY"
  # The arguments are left as they are.
  echo "a: $a, b: $b"

  # Change a vector in place, as "+=" does.
  local vector="$a"
  mut_vector_add "$b"
  mut_vector_add "$b"
  echo "$a + $b + $b = $vector"

  # A leading zero is refused, as $((...)) would read it as octal.
  if ! reply_vector_new 010 1
  then
    echo "The coordinates were refused."
  fi
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (vector-operation.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  do_vector_operation "$@"
fi
