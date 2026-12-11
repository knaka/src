# vim: set filetype=sh tabstop=2 shiftwidth=2 expandtab :
# shellcheck shell=sh
set -- __LIB_COMMANDS_SH "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

# Provides commands that are invoked outside of Mise project.

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR . "$OLDPWD" "$@" # shpp:sources
. ./utils.sh
if ! test "${MISE_BIN+set}" && ! has_external_command mise >/dev/null 2>&1
then
  shift 2; set -- _SCRDIR .. "$@" # shpp:sources_chdir
  . ../mise
fi
cd "$3" || exit; shift 3 # /shpp:sources

export MISE_ACTIVATE_AGGRESSIVE=true

# Mise tasks do not require this script.
# is_mise && return

# Define the function $1 to run the command $3 (default: $1) of the tool $2 through mise, unless the command $1 is installed. The tool spec is quoted in single quotes and must not contain one.
mise_command_fallback() {
  has_external_command "$1" && return
  eval "$1() { \"\${MISE_BIN-mise}\" exec '$2' -- '${3-$1}' \"\$@\"; }"
}

mise_command_fallback caddy caddy@latest
mise_command_fallback chezmoi chezmoi@latest
# mise_command_fallback claude npm:@anthropic-ai/claude-code@latest
# mise_command_fallback gemini npm:@google/gemini-cli@latest
mise_command_fallback ghq ghq@latest
mise_command_fallback go go@latest
mise_command_fallback gofmt go@latest
mise_command_fallback gum gum@latest
mise_command_fallback htmlq htmlq@latest
mise_command_fallback jmespath jmespath@latest jp
mise_command_fallback jq jq@latest
mise_command_fallback lua lua@latest
mise_command_fallback mdpp packslip:github.com/knaka/mdpp@0.9.19
mise_command_fallback mlr miller@latest
mise_command_fallback node node@latest
mise_command_fallback npm node@latest
mise_command_fallback npx node@latest
mise_command_fallback python python@latest
mise_command_fallback skills npm:skills@latest
mise_command_fallback tblcalc packslip:github.com/knaka/tblcalc@0.9.9
mise_command_fallback yj yj@latest # sclevine/yj: CLI - Convert between YAML, TOML, JSON, and HCL. Preserves map order. https://github.com/sclevine/yj
mise_command_fallback yq yq@latest
