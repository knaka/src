# Enable the Git hooks in .githooks/ of the project, for mise to source with `_.source` in `[env]`. mise sources this file with Bash.

which git >/dev/null || return 0

test -n "${CI-}" && return
cd "${BASH_SOURCE[0]%[/\\]*}"/.. || return
if test -d .githooks &&
  test -e .git &&
  test "$(git config --get core.hooksPath)" != .githooks
then
  git config core.hooksPath .githooks
fi
