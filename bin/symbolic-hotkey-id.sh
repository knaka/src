#!/usr/bin/env sh
set -- _BIN_SYMBOLIC_HOTKEY_ID_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

# Print the shortcuts in "System Settings > Keyboard > Keyboard Shortcuts" as lines of "ID<TAB>enabled<TAB>parameters", sorted for join(1). The parameters are the character code, the key code, and the modifier flags of the key combination.
list_symbolic_hotkeys_8f3c2d1() {
  defaults export com.apple.symbolichotkeys - \
  | plutil -convert json -o - - \
  | jq --raw-output '
      .AppleSymbolicHotKeys // {}
      | to_entries[]
      | [.key, (.value.enabled | tostring), (.value.value.parameters // [] | map(tostring) | join(","))]
      | @tsv
    ' \
  | sort
}

# Find the IDs of the shortcuts in "System Settings > Keyboard > Keyboard Shortcuts" by comparing the settings before and after the user toggles or changes one of them.
symbolic_hotkey_id() {
  is_macos || return 1
  init_temp_dir
  list_symbolic_hotkeys_8f3c2d1 >"$TEMP_DIR"/before.tsv
  # Open the "Keyboard Shortcuts..." sheet of the Keyboard page of System Settings.
  # — [Apple System Preferences URL Schemes](https://gist.github.com/dvessel/2b6ad97b2da16d445671b39618221aab)
  open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts"
  echo "Toggle or change the shortcuts to find in \"System Settings > Keyboard > Keyboard Shortcuts...\", then press Enter." >&2
  read -r _ </dev/tty
  list_symbolic_hotkeys_8f3c2d1 >"$TEMP_DIR"/after.tsv
  # Entries are missing until a shortcut is changed for the first time, so print "-" for the missing side.
  join -t "$(printf '\t')" -a 1 -a 2 -e - -o 0,1.2,1.3,2.2,2.3 "$TEMP_DIR"/before.tsv "$TEMP_DIR"/after.tsv \
  | awk -F '\t' '
      $2 != $4 || $3 != $5 {
        printf "%s\tenabled: %s -> %s\tparameters: %s -> %s\n", $1, $2, $4, $3, $5
        found = 1
      }
      END {
        if (!found) {
          print "No changes found." > "/dev/stderr"
          exit 1
        }
      }
    '
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (symbolic-hotkey-id.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  symbolic_hotkey_id "$@"
fi
