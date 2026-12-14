#!/usr/bin/env sh
# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- _BIN_BREW_APPLY_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Idempotently installs the packages listed in the declarative ~/.Brewfile. Packages not listed there are uninstalled without asking, as --force-cleanup is given.
brew_apply() {
  brew bundle --global install --force-cleanup "$@"
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (brew-apply.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  brew_apply "$@"
fi
