# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_DATETIME_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# The ISO datetime strings handled here are of the ISO 8601 extended format, with the date and the time joined by "T" and a time zone always given, as RFC 3339 requires:
#   Input:  YYYY-MM-DDThh:mm:ss[.fraction](Z|+hh:mm|+hhmm|+hh), where "+" may be "-" and "Z" may be "z". The fraction of a second is accepted but dropped.
#   Output: YYYY-MM-DDThh:mm:ss(Z|+hh:mm), with "Z" for UTC.
# A datetime without a time zone, which ISO 8601 regards as local time, is rejected as an error, so that every datetime can be normalized unambiguously. The epoch seconds are counted in UTC.
# [RFC 3339 vs ISO 8601](https://ijmacd.github.io/rfc3339-iso8601/)
# A mut_<variable>_<verb> function sets or updates the caller's $datetime_iso or $datetime_epoch, which the caller declares with `local` first. It runs no command substitution of its own beyond the external command it needs, and a failure reaches the caller as it is. Each of the other conversions prints the value, and is a wrapper of a mut_ function, for use in a command substitution.
# The components of an ISO datetime are extracted into $datetime_year, $datetime_month, $datetime_day, $datetime_hour, $datetime_minute, $datetime_second and $datetime_timezone, in the same way.

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

readonly DATETIME_ISO_FORMAT='%Y-%m-%dT%H:%M:%S%z'
readonly DATETIME_ISO_FORMAT_UTC='%Y-%m-%dT%H:%M:%SZ'

# Messages for "${1:?...}" in a function that takes an ISO datetime, epoch seconds or a file as its argument. The shell prints them after "1:", and exits.
readonly MSG_DATETIME_ISO_NOT_GIVEN="the ISO datetime must be given"
readonly MSG_DATETIME_EPOCH_NOT_GIVEN="the epoch seconds must be given"
readonly MSG_DATETIME_FILE_NOT_GIVEN="the file must be given"
readonly MSG_DATETIME_ANY_NOT_GIVEN="the ISO datetime, the epoch seconds or the file must be given"

# Normalize the time zone at the end of the caller's $datetime_iso, which date(1) writes as "+0900" or "+09:00": "+0000", "-00:00" and so on into "Z", and "+0900" into "+09:00". Any other datetime is left as it is.
# Usage: mut_datetime_iso_normalize_timezone
mut_datetime_iso_normalize_timezone() {
  # Fail if $datetime_iso is unset or empty, whether or not nounset is on.
  local s="${datetime_iso:?$MSG_MUT_VAR_EMPTY}"
  case "$s" in
    (*[+-]00:00) s="${s%??????}Z";;
    (*[+-]0000) s="${s%?????}Z";;
    (*[+-][0-9][0-9][0-9][0-9]) s="${s%??}:${s#"${s%??}"}";;
  esac
  datetime_iso="$s"
}

datetime_iso_normalize_timezone() {
  local datetime_iso="$1"
  mut_datetime_iso_normalize_timezone
  printf '%s\n' "$datetime_iso"
}

mut_datetime_iso_now() {
  : "${datetime_iso?$MSG_MUT_VAR_UNDECLARED}"
  if is_bbwin
  then
    # -I[SPEC]: Output ISO-8601 date / SPEC=date (default), hours, minutes, seconds or ns
    datetime_iso="$(date -Iseconds)"
  elif is_macos
  then
    # -j: Do not try to set the dates
    datetime_iso="$(date -j +"$DATETIME_ISO_FORMAT")"
  else
    datetime_iso="$(date +"$DATETIME_ISO_FORMAT")"
  fi
  mut_datetime_iso_normalize_timezone
}

# Set the caller's $datetime_iso to the ISO datetime of the UNIX epoch seconds, in the local time zone, or in UTC with TZ=UTC0.
# Usage: mut_datetime_iso_from_epoch <epoch>
# Example: mut_datetime_iso_from_epoch 1704078000  # datetime_iso=2024-01-01T12:00:00+09:00
mut_datetime_iso_from_epoch() {
  : "${datetime_iso?$MSG_MUT_VAR_UNDECLARED}"
  local epoch="${1:?$MSG_DATETIME_EPOCH_NOT_GIVEN}"
  if is_macos
  then
    # -j: Do not try to set the dates. -r: Use the given epoch seconds.
    datetime_iso="$(date -j -r "$epoch" +"$DATETIME_ISO_FORMAT")"
  else
    datetime_iso="$(date -d @"$epoch" +"$DATETIME_ISO_FORMAT")"
  fi || return
  mut_datetime_iso_normalize_timezone
}

# Set the caller's $datetime_epoch to the current time in UNIX epoch seconds. $datetime_epoch is always in seconds, as the other "epoch" of this file.
# Usage: mut_datetime_epoch_now
mut_datetime_epoch_now() {
  : "${datetime_epoch?$MSG_MUT_VAR_UNDECLARED}"
  # "%s" is not in POSIX, but date(1) of GNU, BSD and BusyBox supports it.
  datetime_epoch="$(date +%s)"
}

# Set the caller's $datetime_epoch to the UNIX epoch seconds of the ISO datetime. A datetime without a time zone is rejected, rather than regarded as local. The fraction of a second is dropped.
# Usage: mut_datetime_epoch_from_iso <ISO_datetime>
# Example: mut_datetime_epoch_from_iso 2024-01-01T12:00:00+09:00  # datetime_epoch=1704078000
mut_datetime_epoch_from_iso() {
  : "${datetime_epoch?$MSG_MUT_VAR_UNDECLARED}"
  local iso="${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  local datetime_timezone=
  mut_datetime_timezone_from_iso "$iso"
  local zone="$datetime_timezone"
  if test -z "$zone"
  then
    echo "No time zone in \"$iso\"." >&2
    return 1
  fi
  if is_macos
  then
    # BSD date(1) reads the time zone with "%z" only as "+0900". Normalize "Z", "+09:00" and "+09" into that form, and drop the fraction of a second, which it cannot read either.
    local time="${iso#*T}"
    time="${time%%[.,Zz+-]*}"
    case "$zone" in
      ([Zz]) zone=+0000;;
      ([+-][0-9][0-9]:[0-9][0-9]) zone="${zone%:*}${zone##*:}";;
      ([+-][0-9][0-9]) zone="${zone}00";;
    esac
    datetime_epoch="$(date -j -f "$DATETIME_ISO_FORMAT" "${iso%%T*}T$time$zone" +%s)"
  elif is_windows
  then
    datetime_epoch="$(pwsh.exe -NoProfile -Command "Get-Date \"$iso\" -UFormat %s")"
  else
    datetime_epoch="$(date -d "$iso" +%s)"
  fi
}

# Output current date and time in ISO-8601 format.
# Usage: datetime_iso_now
# Example: datetime_iso_now  # => 2024-01-01T12:00:00+09:00
datetime_iso_now() {
  local datetime_iso=
  mut_datetime_iso_now || return
  printf '%s\n' "$datetime_iso"
}

# Convert an ISO-8601 date string to UNIX epoch seconds.
# Usage: iso_to_epoch <ISO_time>
# Example: iso_to_epoch 2024-01-01T12:00:00+0900  # => 1704078000
iso_to_epoch() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_epoch_from_iso would.
  if test -z "${1-}"
  then
    echo "No ISO datetime is given." >&2
    return 1
  fi
  local datetime_epoch=
  mut_datetime_epoch_from_iso "$1" || return
  printf '%s\n' "$datetime_epoch"
}

# Convert UNIX epoch seconds to an ISO-8601 date string.
# Usage: epoch_to_iso <epoch>
# Example: epoch_to_iso 1704078000  # => 2024-01-01T12:00:00+09:00
epoch_to_iso() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_iso_from_epoch would.
  test -n "${1-}" || return 1
  local datetime_iso=
  mut_datetime_iso_from_epoch "$1" || return
  printf '%s\n' "$datetime_iso"
}

# Touch files, setting their modification time to the given ISO-8601 time.
# Usage: touch_iso --mtime=<ISO_time> <file>...
# Example: touch_iso --mtime=2024-01-01T12:00:00Z file.txt
touch_iso() {
  local datetime_iso=
  OPTIND=1; while getopts _-:d: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (d|mtime) datetime_iso="$OPTARG";;
      ('?') return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  if test -z "$datetime_iso"
  then
    echo "Usage: $(arg0_basename) --mtime=<ISO_time> <file>..." >&2
    return 1
  fi
  local datetime_timezone=
  mut_datetime_timezone_from_iso "$datetime_iso"
  if test -z "$datetime_timezone"
  then
    echo "No time zone in \"$datetime_iso\"." >&2
    return 1
  fi
  if is_bbwin
  then
    # BusyBox date(1) does not seem to handle "%z". Use PowerShell to do this.
    local file
    for file in "$@"
    do
      pwsh.exe -NoProfile -Command "Set-ItemProperty \"$file\" -Name LastWriteTime -Value \"$datetime_iso\""
    done
    return
  fi
  if is_macos
  then
    # BSD touch(1) accepts no time zone other than "Z". Convert to UTC.
    mut_datetime_iso_to_utc || return
  fi
  touch -d "$datetime_iso" "$@"
}

# Touch files, setting their modification time to the given UNIX epoch seconds.
# Usage: touch_epoch --mtime=<epoch> <file>...
# Example: touch_epoch --mtime=1704078000 file.txt
touch_epoch() {
  local mtime_epoch=
  OPTIND=1; while getopts _-:d: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (d|mtime) mtime_epoch="$OPTARG";;
      ('?') return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  if is_macos
  then
    # BSD touch(1) takes no epoch seconds, and no time zone but "Z" in -d. -u: Format in UTC.
    touch -d "$(date -u -r "$mtime_epoch" +"$DATETIME_ISO_FORMAT_UTC")" "$@"
  else
    touch -d @"$mtime_epoch" "$@"
  fi
}

# Set the caller's $datetime_iso to the last modification time of the file, in the local time zone, or in UTC with TZ=UTC0.
# Usage: mut_datetime_iso_from_mtime <file>
mut_datetime_iso_from_mtime() {
  : "${datetime_iso?$MSG_MUT_VAR_UNDECLARED}"
  local file="${1:?$MSG_DATETIME_FILE_NOT_GIVEN}"
  if is_macos
  then
    # S: String
    # a, m, c, B: Last accessed or modified, or when the inode was last changed, or the birth time of the inode
    datetime_iso="$(stat -f "%Sm" -t "$DATETIME_ISO_FORMAT" "$file")"
  elif is_bbwin
  then
    local epoch
    epoch="$(stat -c "%Y" "$file")" || return
    datetime_iso="$(date -d @"$epoch" -Iseconds)"
  else
    datetime_iso="$(date --date "$(stat --format "%y" "$file")" +"$DATETIME_ISO_FORMAT")"
  fi || return
  mut_datetime_iso_normalize_timezone
}

# Output last modification time of a file in ISO-8601 format.
# Usage: last_mod_iso <file>
# Example: last_mod_iso file.txt  # => 2024-01-01T12:00:00+09:00
last_mod_iso() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_iso_from_mtime would.
  test -n "${1-}" || return 1
  local datetime_iso=
  mut_datetime_iso_from_mtime "$1" || return
  printf '%s\n' "$datetime_iso"
}

# Set the caller's $datetime_epoch to the last modification time of the file in UNIX epoch seconds.
# Usage: mut_datetime_epoch_from_mtime <file>
mut_datetime_epoch_from_mtime() {
  : "${datetime_epoch?$MSG_MUT_VAR_UNDECLARED}"
  local file="${1:?$MSG_DATETIME_FILE_NOT_GIVEN}"
  if is_macos
  then
    # m: Last modified, as epoch seconds without -t
    datetime_epoch="$(stat -f "%m" "$file")"
  elif is_bbwin
  then
    # BusyBox stat(1) has no long options.
    datetime_epoch="$(stat -c "%Y" "$file")"
  else
    datetime_epoch="$(stat --format "%Y" "$file")"
  fi
}

# Output last modification time of a file in UNIX epoch seconds.
# Usage: last_mod_epoch <file>
# Example: last_mod_epoch file.txt  # => 1704078000
last_mod_epoch() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_epoch_from_mtime would.
  test -n "${1-}" || return 1
  local datetime_epoch=
  mut_datetime_epoch_from_mtime "$1" || return
  printf '%s\n' "$datetime_epoch"
}

# ==========================================================================
#region Extract ISO datetime components.

# Set the caller's $datetime_year to the year of the ISO datetime.
# Usage: mut_datetime_year_from_iso <ISO_datetime>
# Example: mut_datetime_year_from_iso 2025-01-02T12:23:34+0900  # datetime_year=2025
mut_datetime_year_from_iso() {
  : "${datetime_year?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_year="${1%%-*}"
}

# Output the year of the ISO datetime.
# Usage: datetime_iso_year <ISO_datetime>
datetime_iso_year() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_year_from_iso would.
  test -n "${1-}" || return 1
  local datetime_year=
  mut_datetime_year_from_iso "$1"
  printf '%s\n' "$datetime_year"
}

# Set the caller's $datetime_month to the month of the ISO datetime.
# Usage: mut_datetime_month_from_iso <ISO_datetime>
# Example: mut_datetime_month_from_iso 2025-01-02T12:23:34+0900  # datetime_month=01
mut_datetime_month_from_iso() {
  : "${datetime_month?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_month="${1#*-}"
  datetime_month="${datetime_month%%-*}"
}

# Output the month of the ISO datetime.
# Usage: datetime_iso_month <ISO_datetime>
datetime_iso_month() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_month_from_iso would.
  test -n "${1-}" || return 1
  local datetime_month=
  mut_datetime_month_from_iso "$1"
  printf '%s\n' "$datetime_month"
}

# Set the caller's $datetime_day to the day of the ISO datetime.
# Usage: mut_datetime_day_from_iso <ISO_datetime>
# Example: mut_datetime_day_from_iso 2025-01-02T12:23:34+0900  # datetime_day=02
mut_datetime_day_from_iso() {
  : "${datetime_day?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_day="${1#*-}"
  datetime_day="${datetime_day#*-}"
  datetime_day="${datetime_day%%T*}"
}

# Output the day of the ISO datetime.
# Usage: datetime_iso_day <ISO_datetime>
datetime_iso_day() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_day_from_iso would.
  test -n "${1-}" || return 1
  local datetime_day=
  mut_datetime_day_from_iso "$1"
  printf '%s\n' "$datetime_day"
}

# Set the caller's $datetime_hour to the hour of the ISO datetime.
# Usage: mut_datetime_hour_from_iso <ISO_datetime>
# Example: mut_datetime_hour_from_iso 2025-01-02T12:23:34+0900  # datetime_hour=12
mut_datetime_hour_from_iso() {
  : "${datetime_hour?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_hour="${1#*T}"
  datetime_hour="${datetime_hour%%:*}"
}

# Output the hour of the ISO datetime.
# Usage: datetime_iso_hour <ISO_datetime>
datetime_iso_hour() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_hour_from_iso would.
  test -n "${1-}" || return 1
  local datetime_hour=
  mut_datetime_hour_from_iso "$1"
  printf '%s\n' "$datetime_hour"
}

# Set the caller's $datetime_minute to the minute of the ISO datetime.
# Usage: mut_datetime_minute_from_iso <ISO_datetime>
# Example: mut_datetime_minute_from_iso 2025-01-02T12:23:34+0900  # datetime_minute=23
mut_datetime_minute_from_iso() {
  : "${datetime_minute?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_minute="${1#*T}"
  datetime_minute="${datetime_minute#*:}"
  datetime_minute="${datetime_minute%%:*}"
}

# Output the minute of the ISO datetime.
# Usage: datetime_iso_minute <ISO_datetime>
datetime_iso_minute() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_minute_from_iso would.
  test -n "${1-}" || return 1
  local datetime_minute=
  mut_datetime_minute_from_iso "$1"
  printf '%s\n' "$datetime_minute"
}

# Set the caller's $datetime_second to the second of the ISO datetime.
# Usage: mut_datetime_second_from_iso <ISO_datetime>
# Example: mut_datetime_second_from_iso 2025-01-02T12:23:34+0900  # datetime_second=34
mut_datetime_second_from_iso() {
  : "${datetime_second?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_second="${1#*T}"
  datetime_second="${datetime_second#*:}"
  datetime_second="${datetime_second#*:}"
  # Drop what follows the digits, such as the fraction of a second and the time zone ("Z" or "+0900").
  datetime_second="${datetime_second%%[!0-9]*}"
}

# Output the second of the ISO datetime.
# Usage: datetime_iso_second <ISO_datetime>
datetime_iso_second() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_second_from_iso would.
  test -n "${1-}" || return 1
  local datetime_second=
  mut_datetime_second_from_iso "$1"
  printf '%s\n' "$datetime_second"
}

# Set the caller's $datetime_timezone to the time zone of the ISO datetime. The time zone is what follows the time, starting with "Z", "+" or "-", such as "Z", "+0900" or "-05:00". It is empty if not given.
# Usage: mut_datetime_timezone_from_iso <ISO_datetime>
# Example: mut_datetime_timezone_from_iso 2025-01-02T12:23:34+0900  # datetime_timezone=+0900
mut_datetime_timezone_from_iso() {
  : "${datetime_timezone?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  datetime_timezone="${1#*T}"
  datetime_timezone="${datetime_timezone#"${datetime_timezone%%[Zz+-]*}"}"
}

# Output the time zone of the ISO datetime.
# Usage: datetime_iso_timezone <ISO_datetime>
datetime_iso_timezone() {
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_timezone_from_iso would.
  test -n "${1-}" || return 1
  local datetime_timezone=
  mut_datetime_timezone_from_iso "$1"
  printf '%s\n' "$datetime_timezone"
}

# Set the caller's $datetime_year, $datetime_month, $datetime_day, $datetime_hour, $datetime_minute, $datetime_second and $datetime_timezone to the components of the ISO datetime at once. The caller declares all of them.
# Usage: mut_datetime_components_from_iso <ISO_datetime>
# Example: mut_datetime_components_from_iso 2025-01-02T12:23:34+0900  # datetime_year=2025 ... datetime_timezone=+0900
mut_datetime_components_from_iso() {
  : "${1:?$MSG_DATETIME_ISO_NOT_GIVEN}"
  mut_datetime_year_from_iso "$1"
  mut_datetime_month_from_iso "$1"
  mut_datetime_day_from_iso "$1"
  mut_datetime_hour_from_iso "$1"
  mut_datetime_minute_from_iso "$1"
  mut_datetime_second_from_iso "$1"
  mut_datetime_timezone_from_iso "$1"
}

#endregion

# ==========================================================================
#region Convert ISO datetime.

# Convert the caller's $datetime_iso, which has a time zone, to UTC.
# Usage: mut_datetime_iso_to_utc
# Example: datetime_iso=2025-01-01T09:00:00+0900; mut_datetime_iso_to_utc  # datetime_iso=2025-01-01T00:00:00Z
mut_datetime_iso_to_utc() {
  local datetime_epoch=
  mut_datetime_epoch_from_iso "${datetime_iso:?$MSG_MUT_VAR_EMPTY}" || return
  # -u: Use UTC, rather than TZ=UTC0, which could remain set after a function call on some shells.
  if is_macos
  then
    datetime_iso="$(date -j -u -r "$datetime_epoch" +"$DATETIME_ISO_FORMAT_UTC")"
  else
    datetime_iso="$(date -u -d @"$datetime_epoch" +"$DATETIME_ISO_FORMAT_UTC")"
  fi
}

# Convert the ISO datetime with a time zone to UTC.
# Usage: datetime_iso_to_utc <ISO_datetime>
# Example: datetime_iso_to_utc 2025-01-01T09:00:00+0900  # => 2025-01-01T00:00:00Z
datetime_iso_to_utc() {
  # Return a failure rather than exit, as "${datetime_iso:?...}" of mut_datetime_iso_to_utc would.
  test -n "${1-}" || return 1
  local datetime_iso="$1"
  mut_datetime_iso_to_utc || return
  printf '%s\n' "$datetime_iso"
}

#endregion

# ==========================================================================
#region Compare datetimes, each given as an ISO datetime, epoch seconds or a file.

# Check if the argument is an ISO datetime, which starts with "YYYY-MM-DDT". The rest is not checked.
# Usage: datetime_is_iso <arg>
datetime_is_iso() {
  case "${1-}" in
    ([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T*) return 0;;
    (*) return 1;;
  esac
}

# Check if the argument is epoch seconds, which consist only of digits, with "-" before them if negative.
# Usage: datetime_is_epoch <arg>
datetime_is_epoch() {
  case "${1#-}" in
    (""|*[!0-9]*) return 1;;
    (*) return 0;;
  esac
}

# Set the caller's $datetime_epoch to the UNIX epoch seconds of the argument: an ISO datetime, epoch seconds as they are, or otherwise the last modification time of the file. A file whose name looks like epoch seconds, such as "1704078000", is given as "./1704078000".
# Usage: mut_datetime_epoch_from <ISO_datetime|epoch|file>
# Example: mut_datetime_epoch_from 2024-01-01T12:00:00+09:00  # datetime_epoch=1704078000
mut_datetime_epoch_from() {
  : "${datetime_epoch?$MSG_MUT_VAR_UNDECLARED}"
  : "${1:?$MSG_DATETIME_ANY_NOT_GIVEN}"
  if datetime_is_iso "$1"
  then
    mut_datetime_epoch_from_iso "$1"
  elif datetime_is_epoch "$1"
  then
    datetime_epoch="$1"
  else
    mut_datetime_epoch_from_mtime "$1"
  fi
}

# Compare two datetimes with the operator of test(1), each given as an ISO datetime, epoch seconds or a file, in seconds. The exit status is 0 if true, 1 if false, and 2 on an error, as that of test(1).
# Usage: datetime_test <datetime> (-lt|-le|-eq|-ne|-ge|-gt) <datetime>
# Example: datetime_test file.txt -lt 2024-01-01T12:00:00+09:00
datetime_test() {
  if test $# -ne 3 || test -z "$1" || test -z "$3"
  then
    echo "Usage: datetime_test <datetime> (-lt|-le|-eq|-ne|-ge|-gt) <datetime>" >&2
    return 2
  fi
  case "$2" in
    (-lt|-le|-eq|-ne|-ge|-gt) ;;
    (*)
      echo "Unknown operator: $2" >&2
      return 2
      ;;
  esac
  local datetime_epoch=
  mut_datetime_epoch_from "$1" || return 2
  local lhs="$datetime_epoch"
  mut_datetime_epoch_from "$3" || return 2
  local rhs="$datetime_epoch"
  # Compare as decimal numbers with test(1), rather than in $((...)), which reads a number with a leading "0" as octal.
  test "$lhs" "$2" "$rhs"
}

#endregion
