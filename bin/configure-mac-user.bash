#!/usr/bin/env bash
# vim: set filetype=bash tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=bash
_loaded() { case "${_ids-}" in (*$1*) ;; (*) _ids="$1,${_ids-}"; false;; esac; }; _loaded 191d016 && return 0

pushd "${BASH_SOURCE[0]%[/\\]*}" >/dev/null 2>&1 || pushd . >/dev/null
. ../.lib/utils.sh
. ./ext2uti.bash
popd >/dev/null || exit

# file://./sleep-if-lid-stays-closed.direct.bash
# file://./warn-awake-if-lid-stays-closed.direct.bash
# file://./displaysleep-if-user-stays-idle.direct.bash
# file://./sleep-if-user-stays-idle.direct.bash
gen_crontab_2c8ab95() { cat <<EOF
*/1 * * * * bash $PWD/sleep-if-lid-stays-closed.direct.bash
*/5 * * * * bash $PWD/warn-awake-if-lid-stays-closed.direct.bash
*/1 * * * * bash $PWD/displaysleep-if-user-stays-idle.direct.bash
*/5 * * * * bash $PWD/sleep-if-user-stays-idle.direct.bash
EOF
}

# Enable or disable a shortcut in "System Settings > Keyboard > Keyboard Shortcuts" by its ID, keeping its key combination. Find the IDs with `symbolic-hotkey-id.sh`. Run `activateSettings -u` afterwards to apply the changes without logging out.
set_symbolic_hotkey_enabled() {
  local id="$1"
  # "true" or "false".
  local enabled="$2"
  local plist
  plist="$(mktemp)"
  # Edit an exported copy and import it rather than the plist file itself, which the preferences daemon caches and may overwrite.
  defaults export com.apple.symbolichotkeys "$plist"
  if ! /usr/libexec/PlistBuddy -c "Set :AppleSymbolicHotKeys:$id:enabled $enabled" "$plist"
  then
    echo "Shortcut $id has no entry yet. Change it once in System Settings first." >&2
    rm -f "$plist"
    return 1
  fi
  defaults import com.apple.symbolichotkeys "$plist"
  rm -f "$plist"
}

configure_mac_user() {
  is_macos || return 1
  # スクリーンロックからの復帰には即パスワード要求
  if sysadminctl -screenLock status 2>&1 | grep_quiet immediate
  then
    echo "Password is already required immediately after the screen lock." >&2
  else
    sysadminctl -password - -screenLock immediate
    # sysadminctl -password - -screenLock 10
  fi

  if ! diff <(crontab -l) <(gen_crontab_2c8ab95)
  then
    gen_crontab_2c8ab95 | crontab
  fi

  # Disable shortcuts in "System Settings > Keyboard > Keyboard Shortcuts".
  # 53: "Decrease display brightness", bound to F14, which would take F14 away from the other applications.
  set_symbolic_hotkey_enabled 53 false
  # 54: "Increase display brightness", bound to F15.
  set_symbolic_hotkey_enabled 54 false
  /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u

  # Associate specific file extensions with the editor.
  local exts=(
    .bash
    .md
    .sh
    .txt
  )
  if ! has_external_command duti
  then
    echo 'This script requires "duti" command installed.' >&2
    exit 1
  fi
  local editor_app_path="/Applications/Visual Studio Code.app"
  test -d "$editor_app_path" || return 1
  local editor_info_path="$editor_app_path"/Contents/Info.plist
  local editor_bundle_id
  editor_bundle_id="$(defaults read "$editor_info_path" CFBundleIdentifier)"
  local ext
  for ext in "${exts[@]}"
  do
    local uti
    uti="$(ext2uti "$ext")"
    echo "ext: $ext -> uti: $uti" >&2
    duti -s "$editor_bundle_id" "$uti" all
  done
  for ext in "${exts[@]}"
  do
    echo "$ext:"
    duti -x "$ext" | sed -e 's/^/  /'
  done
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  configure_mac_user "$@"
fi
