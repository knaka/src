# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_DATETIME_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# The ISO datetime strings handled here are of the ISO 8601 extended format, with the date and the time joined by "T" and a time zone always given, as RFC 3339 requires:
#   Input:  YYYY-MM-DDThh:mm:ss[.fraction](Z|+hh:mm|+hhmm|+hh), where "+" may be "-" and "Z" may be "z". The fraction of a second is accepted but dropped.
#   Output: YYYY-MM-DDThh:mm:ss(Z|+hh:mm), with "Z" for UTC.
# A datetime without a time zone, which ISO 8601 regards as local time, is rejected as an error, so that every datetime can be normalized unambiguously. The epoch seconds are counted in UTC.
# [RFC 3339 vs ISO 8601](https://ijmacd.github.io/rfc3339-iso8601/)
# Each function that outputs a value prints it, or assigns it to the variable given with "-v var" as printf of Bash does. The value is computed by an inner function with a hash-suffixed name, which sets it to result_b20e134 and is free to use any local variables, so that they do not shadow the variable whose name is given by the caller.

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

readonly DATETIME_ISO_FORMAT='%Y-%m-%dT%H:%M:%S%z'
readonly DATETIME_ISO_FORMAT_UTC='%Y-%m-%dT%H:%M:%SZ'

result_b20e134=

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
  local epoch="${1:?the epoch seconds must be given}"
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
  local iso="${1:?the ISO datetime must be given}"
  local zone
  datetime_iso_timezone_8324622 "$iso"; zone="$result_b20e134"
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
# Usage: datetime_iso_now [-v var]
# Example: datetime_iso_now  # => 2024-01-01T12:00:00+09:00
datetime_iso_now() {
  local var_name_6b8cd62=
  test "${1-}" = "-v" && var_name_6b8cd62="$2" && shift 2
  if test "$var_name_6b8cd62" = datetime_iso
  then
    # The local below would hide the caller's variable, so update it directly.
    mut_datetime_iso_now
    return
  fi
  local datetime_iso=
  mut_datetime_iso_now || return
  print_to "$var_name_6b8cd62" "$datetime_iso"
}

# Convert an ISO-8601 date string to UNIX epoch seconds.
# Usage: iso_to_epoch [-v var] <ISO_time>
# Example: iso_to_epoch 2024-01-01T12:00:00+0900  # => 1704078000
iso_to_epoch() {
  local var_name_b273087=
  test "${1-}" = "-v" && var_name_b273087="$2" && shift 2
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_epoch_from_iso would.
  if test -z "${1-}"
  then
    echo "No ISO datetime is given." >&2
    return 1
  fi
  if test "$var_name_b273087" = datetime_epoch
  then
    # The local below would hide the caller's variable, so update it directly.
    mut_datetime_epoch_from_iso "$1"
    return
  fi
  local datetime_epoch=
  mut_datetime_epoch_from_iso "$1" || return
  print_to "$var_name_b273087" "$datetime_epoch"
}

# Convert UNIX epoch seconds to an ISO-8601 date string.
# Usage: epoch_to_iso [-v var] <epoch>
# Example: epoch_to_iso 1704078000  # => 2024-01-01T12:00:00+09:00
epoch_to_iso() {
  local var_name_9e0e638=
  test "${1-}" = "-v" && var_name_9e0e638="$2" && shift 2
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_iso_from_epoch would.
  test -n "${1-}" || return 1
  if test "$var_name_9e0e638" = datetime_iso
  then
    # The local below would hide the caller's variable, so update it directly.
    mut_datetime_iso_from_epoch "$1"
    return
  fi
  local datetime_iso=
  mut_datetime_iso_from_epoch "$1" || return
  print_to "$var_name_9e0e638" "$datetime_iso"
}

# Touch files, setting their modification time to the given ISO-8601 time.
# Usage: touch_iso --mtime=<ISO_time> <file>...
# Example: touch_iso --mtime=2024-01-01T12:00:00Z file.txt
touch_iso() {
  local mtime=
  OPTIND=1; while getopts _-:d: OPT
  do
    test "$OPT" = - && OPT="${OPTARG%%=*}" && OPTARG="${OPTARG#"$OPT"=}"
    case "$OPT" in
      (d|mtime) mtime="$OPTARG";;
      (?) return 1;;
      (*) echo "$0: illegal option -- $OPT" >&2; return 1;;
    esac
  done
  shift $((OPTIND-1))

  if test -z "$mtime"
  then
    echo "Usage: $(arg0_basename) --mtime=<ISO_time> <file>..." >&2
    return 1
  fi
  local zone
  datetime_iso_timezone_8324622 "$mtime"; zone="$result_b20e134"
  if test -z "$zone"
  then
    echo "No time zone in \"$mtime\"." >&2
    return 1
  fi
  if is_bbwin
  then
    # BusyBox date(1) does not seem to handle "%z". Use PowerShell to do this.
    local file
    for file in "$@"
    do
      pwsh.exe -NoProfile -Command "Set-ItemProperty \"$file\" -Name LastWriteTime -Value \"$mtime\""
    done
    return
  fi
  if is_macos
  then
    # BSD touch(1) accepts no time zone other than "Z". Convert to UTC through the epoch, so that any form that iso_to_epoch accepts can be given.
    local epoch
    epoch="$(iso_to_epoch "$mtime")" || return $?
    mtime="$(TZ=UTC0 date -j -r "$epoch" +"$DATETIME_ISO_FORMAT_UTC")"
  fi
  touch -d "$mtime" "$@"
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
      (?) return 1;;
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
  local file="${1:?the file must be given}"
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
# Usage: last_mod_iso [-v var] <file>
# Example: last_mod_iso file.txt  # => 2024-01-01T12:00:00+09:00
last_mod_iso() {
  local var_name_ccb3c5a=
  test "${1-}" = "-v" && var_name_ccb3c5a="$2" && shift 2
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_iso_from_mtime would.
  test -n "${1-}" || return 1
  if test "$var_name_ccb3c5a" = datetime_iso
  then
    # The local below would hide the caller's variable, so update it directly.
    mut_datetime_iso_from_mtime "$1"
    return
  fi
  local datetime_iso=
  mut_datetime_iso_from_mtime "$1" || return
  print_to "$var_name_ccb3c5a" "$datetime_iso"
}

# Set the caller's $datetime_epoch to the last modification time of the file in UNIX epoch seconds.
# Usage: mut_datetime_epoch_from_mtime <file>
mut_datetime_epoch_from_mtime() {
  : "${datetime_epoch?$MSG_MUT_VAR_UNDECLARED}"
  local file="${1:?the file must be given}"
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
# Usage: last_mod_epoch [-v var] <file>
# Example: last_mod_epoch file.txt  # => 1704078000
last_mod_epoch() {
  local var_name_c1e029a=
  test "${1-}" = "-v" && var_name_c1e029a="$2" && shift 2
  # Return a failure rather than exit, as "${1:?...}" of mut_datetime_epoch_from_mtime would.
  test -n "${1-}" || return 1
  if test "$var_name_c1e029a" = datetime_epoch
  then
    # The local below would hide the caller's variable, so update it directly.
    mut_datetime_epoch_from_mtime "$1"
    return
  fi
  local datetime_epoch=
  mut_datetime_epoch_from_mtime "$1" || return
  print_to "$var_name_c1e029a" "$datetime_epoch"
}

# ==========================================================================
#region Extract ISO datetime components.

iso_datetime_year_25dd9ce() {
  local iso_datetime="$1"
  result_b20e134="${iso_datetime%%-*}"
}

# Extract the year of the ISO datetime.
# Usage: iso_datetime_year [-v var] <ISO_datetime>
iso_datetime_year() {
  local var_name_2d11c00=
  test "${1-}" = "-v" && var_name_2d11c00="$2" && shift 2
  iso_datetime_year_25dd9ce "$@" || return $?
  print_to "$var_name_2d11c00" "$result_b20e134"
}

iso_datetime_month_ec3e4f1() {
  local iso_datetime="$1"
  result_b20e134="${iso_datetime#*-}"
  result_b20e134="${result_b20e134%%-*}"
}

# Extract the month of the ISO datetime.
# Usage: iso_datetime_month [-v var] <ISO_datetime>
iso_datetime_month() {
  local var_name_ee105db=
  test "${1-}" = "-v" && var_name_ee105db="$2" && shift 2
  iso_datetime_month_ec3e4f1 "$@" || return $?
  print_to "$var_name_ee105db" "$result_b20e134"
}

iso_datetime_day_bc6befe() {
  local iso_datetime="$1"
  result_b20e134="${iso_datetime#*-}"
  result_b20e134="${result_b20e134#*-}"
  result_b20e134="${result_b20e134%%T*}"
}

# Extract the day of the ISO datetime.
# Usage: iso_datetime_day [-v var] <ISO_datetime>
iso_datetime_day() {
  local var_name_f0b630f=
  test "${1-}" = "-v" && var_name_f0b630f="$2" && shift 2
  iso_datetime_day_bc6befe "$@" || return $?
  print_to "$var_name_f0b630f" "$result_b20e134"
}

iso_datetime_hour_2d32609() {
  local iso_datetime="$1"
  result_b20e134="${iso_datetime#*T}"
  result_b20e134="${result_b20e134%%:*}"
}

# Extract the hour of the ISO datetime.
# Usage: iso_datetime_hour [-v var] <ISO_datetime>
iso_datetime_hour() {
  local var_name_8915ff5=
  test "${1-}" = "-v" && var_name_8915ff5="$2" && shift 2
  iso_datetime_hour_2d32609 "$@" || return $?
  print_to "$var_name_8915ff5" "$result_b20e134"
}

iso_datetime_minute_cbdb6d5() {
  local iso_datetime="$1"
  result_b20e134="${iso_datetime#*T}"
  result_b20e134="${result_b20e134#*:}"
  result_b20e134="${result_b20e134%%:*}"
}

# Extract the minute of the ISO datetime.
# Usage: iso_datetime_minute [-v var] <ISO_datetime>
iso_datetime_minute() {
  local var_name_6d1af76=
  test "${1-}" = "-v" && var_name_6d1af76="$2" && shift 2
  iso_datetime_minute_cbdb6d5 "$@" || return $?
  print_to "$var_name_6d1af76" "$result_b20e134"
}

iso_datetime_second_a08d944() {
  local iso_datetime="$1"
  result_b20e134="${iso_datetime#*T}"
  result_b20e134="${result_b20e134#*:}"
  result_b20e134="${result_b20e134#*:}"
  # Drop what follows the digits, such as the fraction of a second and the time zone ("Z" or "+0900").
  result_b20e134="${result_b20e134%%[!0-9]*}"
}

# Extract the second of the ISO datetime.
# Usage: iso_datetime_second [-v var] <ISO_datetime>
iso_datetime_second() {
  local var_name_2c8d9a8=
  test "${1-}" = "-v" && var_name_2c8d9a8="$2" && shift 2
  iso_datetime_second_a08d944 "$@" || return $?
  print_to "$var_name_2c8d9a8" "$result_b20e134"
}

# The time zone is what follows the time, starting with "Z", "+" or "-", such as "Z", "+0900" or "-05:00". It is empty if not given.
datetime_iso_timezone_8324622() {
  local datetime_iso="$1"
  result_b20e134="${datetime_iso#*T}"
  result_b20e134="${result_b20e134#"${result_b20e134%%[Zz+-]*}"}"
}

# Extract the time zone of the ISO datetime.
# Usage: iso_datetime_timezone [-v var] <ISO_datetime>
iso_datetime_timezone() {
  local var_name_ad4f11f=
  test "${1-}" = "-v" && var_name_ad4f11f="$2" && shift 2
  datetime_iso_timezone_8324622 "$@" || return $?
  print_to "$var_name_ad4f11f" "$result_b20e134"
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
# Usage: iso_datetime_to_utc [-v var] <ISO_datetime>
# Example: iso_datetime_to_utc 2025-01-01T09:00:00+0900  # => 2025-01-01T00:00:00Z
iso_datetime_to_utc() {
  local var_name_d364541=
  test "${1-}" = "-v" && var_name_d364541="$2" && shift 2
  # Return a failure rather than exit, as "${datetime_iso:?...}" of mut_datetime_iso_to_utc would.
  test -n "${1-}" || return 1
  if test "$var_name_d364541" = datetime_iso
  then
    # The local below would hide the caller's variable, so update it directly.
    datetime_iso="$1"
    mut_datetime_iso_to_utc
    return
  fi
  local datetime_iso="$1"
  mut_datetime_iso_to_utc || return
  print_to "$var_name_d364541" "$datetime_iso"
}

#endregion
