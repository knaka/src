# Set $APP_ENV once per mise invocation and keep it for every task of that invocation, for mise to source with `_.source` in `[env]`. mise sources this file with Bash.

# mise loads its configuration again for each task, so .lib/app-env.sh alone would decide $APP_ENV again each time, and could ask the user ("ask") more than once. The first value decided is saved in the invocation directory, and later loads read it back instead.

set -o nounset -o errexit -o pipefail

if test "${INVOCATION_ID+set}" != set
then
  return
fi

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/invocation.sh
popd >/dev/null || exit

dir_75258b3="$(invocation_dir_path)"

# Remove the invocation directories that are more than 24 hours old.
if test -n "$dir_75258b3"
then
  find "${dir_75258b3%/*}" -maxdepth 1 -type d -name 'invocation-*' -mmin +1440 -exec rm -rf {} + 2>/dev/null || :
fi

if test -n "$dir_75258b3" && test -r "$dir_75258b3"/APP_ENV
then
  IFS= read -r APP_ENV <"$dir_75258b3"/APP_ENV || :
  export APP_ENV
fi

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/app-env.sh
popd >/dev/null || exit

if test -n "$dir_75258b3" && ! test -r "$dir_75258b3"/APP_ENV
then
  mkdir -p "$dir_75258b3"
  echo "$APP_ENV" >"$dir_75258b3"/APP_ENV
fi
