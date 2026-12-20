#!/usr/bin/env sh
set -- __LIB_TEST_TESTS_DATETIME_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
. ../.lib/datetime.sh
. ../.lib/assert.sh
. ../.lib/test.sh
cd "$3" || exit; shift 3 # /shpp:sources

test_datetime() {
  skip_if is_bbwin

  init_temp_dir

  local result

  # Outputs current date and time in ISO-8601 format.
  result="$(datetime_iso_now)"
  assert_match '^[[:digit:]]{4}-[[:digit:]]{2}-[[:digit:]]{2}T[[:digit:]]{2}:[[:digit:]]{2}:[[:digit:]]{2}(Z|[+-][[:digit:]]{2}:[[:digit:]]{2})$' "$result"

  # Outputs current date and time in ISO-8601 format in UTC.
  result="$(TZ=UTC0 datetime_iso_now)"
  assert_match '^[[:digit:]]{4}-[[:digit:]]{2}-[[:digit:]]{2}T[[:digit:]]{2}:[[:digit:]]{2}:[[:digit:]]{2}Z$' "$result"

  local file="$TEMP_DIR"/file
  touch "$file"

  # Sets timestamp with UTC date.
  touch_iso --mtime="2024-01-01T12:00:00Z" "$file"
  assert_eq "$(TZ=UTC0 last_mod_iso "$file")" "2024-01-01T12:00:00Z"
  assert_eq "$(TZ=Asia/Tokyo last_mod_iso "$file")" "2024-01-01T21:00:00+09:00"

  # Sets timestamp with a date with timezone offset.
  touch_iso --mtime="2024-01-01T09:00:00+0900" "$file"
  assert_eq "$(TZ=UTC0 last_mod_iso "$file")" "2024-01-01T00:00:00Z"
  assert_eq "$(TZ=Asia/Tokyo last_mod_iso "$file")" "2024-01-01T09:00:00+09:00"

  # Converts date to epoch.
  assert_eq 1735732800 "$(iso_to_epoch "2025-01-01T12:00:00Z")"
  assert_eq 1735700400 "$(iso_to_epoch "2025-01-01T12:00:00+0900")"
  local datetime_epoch=
  mut_datetime_epoch_from_iso "2025-01-01T12:00:00+0900"
  assert_eq 1735700400 "$datetime_epoch"

  # Converts epoch to date.
  assert_eq "2025-01-01T12:00:00Z" "$(TZ=UTC0 epoch_to_iso 1735732800)"
  assert_eq "2025-01-01T12:00:00+09:00" "$(TZ=Asia/Tokyo epoch_to_iso 1735700400)"

  # Extracts each component.
  local iso_datetime="2025-01-02T12:23:34+0000"
  assert_eq "2025" "$(datetime_iso_year "$iso_datetime")"
  assert_eq "01" "$(datetime_iso_month "$iso_datetime")"
  assert_eq "02" "$(datetime_iso_day "$iso_datetime")"
  assert_eq "12" "$(datetime_iso_hour "$iso_datetime")"
  local datetime_hour=
  mut_datetime_hour_from_iso "$iso_datetime"
  assert_eq "$datetime_hour" 12
  assert_eq "23" "$(datetime_iso_minute "$iso_datetime")"
  assert_eq "34" "$(datetime_iso_second "$iso_datetime")"
  assert_eq "+0000" "$(datetime_iso_timezone "$iso_datetime")"
  local datetime_year="" datetime_month="" datetime_day="" datetime_minute="" datetime_second="" datetime_timezone=""
  mut_datetime_components_from_iso "2025-01-02T12:23:34.567-05:30"
  assert_eq "$datetime_year $datetime_month $datetime_day $datetime_hour $datetime_minute $datetime_second $datetime_timezone" "2025 01 02 12 23 34 -05:30"

  # Converts to UTC.
  assert_eq "2025-01-01T00:00:00Z" "$(datetime_iso_to_utc "2025-01-01T09:00:00+0900")"
  assert_eq "2025-01-01T00:00:00Z" "$(datetime_iso_to_utc "2025-01-01T00:00:00Z")"
  assert_eq "2024-02-29T16:00:00Z" "$(datetime_iso_to_utc "2024-03-01T01:00:00+09:00")"
  assert_eq "2025-01-01T01:30:00Z" "$(datetime_iso_to_utc "2024-12-31T20:00:00.123-05:30")"
  assert_eq "1969-12-31T15:00:00Z" "$(datetime_iso_to_utc "1970-01-01T00:00:00+09")"
  local datetime_iso="2024-03-01T01:00:00+09:00"
  mut_datetime_iso_to_utc
  assert_eq "2024-02-29T16:00:00Z" "$datetime_iso"
  assert_false datetime_iso_to_utc "2025-01-01T09:00:00"
}

test_datetime_compare() {
  skip_if is_bbwin

  init_temp_dir

  # Tells the kinds of the arguments.
  assert datetime_is_iso 2024-01-01T12:00:00+09:00
  assert_false datetime_is_iso 1704078000
  assert_false datetime_is_iso 2024-01-01
  assert datetime_is_epoch 1704078000
  assert datetime_is_epoch -1
  assert_false datetime_is_epoch ""
  assert_false datetime_is_epoch -
  assert_false datetime_is_epoch 12a
  assert_false datetime_is_epoch ./1704078000

  # Converts each kind to epoch.
  local file="$TEMP_DIR"/file
  touch_epoch --mtime=1704078000 "$file"
  local datetime_epoch=
  mut_datetime_epoch_from 2024-01-01T12:00:00+09:00
  assert_eq 1704078000 "$datetime_epoch"
  mut_datetime_epoch_from 1704078001
  assert_eq 1704078001 "$datetime_epoch"
  mut_datetime_epoch_from "$file"
  assert_eq 1704078000 "$datetime_epoch"

  # Compares any combination of the kinds.
  assert datetime_test 2024-01-01T12:00:00+09:00 -eq 2024-01-01T03:00:00Z
  assert datetime_test "$file" -eq 2024-01-01T12:00:00+09:00
  assert datetime_test "$file" -lt 1704078001
  assert datetime_test 1704078001 -gt "$file"
  assert_false datetime_test "$file" -gt 2024-01-01T12:00:00+09:00
  assert datetime_test "$file" -le "$file"
  # An unknown operator, or a datetime that cannot be read, is an error.
  local rc=0
  datetime_test "$file" -foo "$file" 2>/dev/null || rc=$?
  assert_eq 2 "$rc"
  rc=0
  datetime_test "$TEMP_DIR"/none -eq "$file" 2>/dev/null || rc=$?
  assert_eq 2 "$rc"
}

test_timezone() {
  # Epoch is in UTC.
  assert_eq 0 "$(iso_to_epoch "1970-01-01T00:00:00Z")"
  assert_eq 0 "$(iso_to_epoch "1970-01-01T09:00:00+0900")"
  local local_datetime
  local_datetime="$(TZ=UTC+3 epoch_to_iso "$(iso_to_epoch "1970-01-01T00:00:00Z")")"
  assert_eq -- "-03:00" "$(datetime_iso_timezone "$local_datetime")"
}
