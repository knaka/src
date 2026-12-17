# vim: set filetype=zsh tabstop=2 shiftwidth=2 expandtab :
# shellcheck disable=all
# No source guard.
# typeset -gA _sourced; [[ -n ${_sourced[${${(%):-%x}:A}]-} ]] && return; _sourced[${${(%):-%x}:A}]=1

pushd -q ${${(%):-%x}:A:h} || return
. ./rc-functions.zsh
popd -q || return
