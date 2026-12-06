set -o nounset -o errexit -o pipefail

pushd "${BASH_SOURCE[0]%[/\\]*}" &>/dev/null || pushd . >/dev/null
. ../.lib/invocation.sh
popd >/dev/null || exit

dir_75258b3="$(invocation_dir_path)"

# Remove the invocation directories that are more than 24 hours old. Each mise process makes one, but nothing removes it unless a task depends on invocation:cleanup. An old one with the PID of this invocation would also make its $APP_ENV be taken for this one's.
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
