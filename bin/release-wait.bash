#!/usr/bin/env bash
set -- _BIN_RELEASE_WAIT_BASH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/utils.sh
popd >/dev/null || exit

# Wait until the release of the latest tag of the form vMAJOR.MINOR.PATCH is published and carries its packslip, so that mise can install it.
release_wait() {
  local latest
  latest="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1)"
  if test -z "$latest"
  then
    echo "No tag of the form vMAJOR.MINOR.PATCH is found." >&2
    return 1
  fi
  local ready err
  while :
  do
    # A draft release is visible to the owner, and the assets are uploaded after the release is created.
    # The fields of --json:
    #   isDraft: true while the release is a draft, which is not published yet.
    #   assets: the files uploaded to the release, each with its file name in .name.
    # `any(.assets[]; .name == "packslip.sigstore.json")`: true when at least one of the assets is named "packslip.sigstore.json", that is, when the packslip has been uploaded.
    # `.assets | length > 0`: true when at least one asset has been uploaded.
    # The error message goes to a temporary file, as the command substitution captures only the output.
    err="$(mktemp)"
    # if ready="$(gh release view "$latest" --json isDraft,assets --jq '(.isDraft | not) and any(.assets[]; .name == "packslip.sigstore.json")' 2>"$err")"
    if ready="$(gh release view "$latest" --json isDraft,assets --jq '(.isDraft | not) and (.assets | length > 0)' 2>"$err")"
    then
      rm -f "$err"
      "$ready" && break
    elif grep --quiet --fixed-strings "release not found" "$err"
    then
      # The release is not created yet: keep waiting. This depends on the English wording of gh(1).
      rm -f "$err"
    else
      cat "$err" >&2
      rm -f "$err"
      return 1
    fi
    echo "Waiting for the release $latest ..." >&2
    sleep 5
  done
  echo "The release is published with its assets." >&2
  echo
  gh release view "$latest"
}

if test "$0" = "${BASH_SOURCE[0]}"
then
  set -o nounset -o errexit -o pipefail
  TAIL_DEPTH=1 release_wait "$@"
fi
