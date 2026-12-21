#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Writes the exported settings JSON to the file the user chose.
#
#   settings-export.sh [--force] <path>   payload on stdin
#
# The file is user-selected: refuse a link, a directory or an existing special
# file, cap the payload, and replace the target through an exclusively created
# file in the same directory (atomic rename, mode 600). An existing regular
# file is refused with exit status 2 unless --force is passed after the UI
# confirmation.

limit=$((256 * 1024))
force=false

if [[ ${1-} == --force ]]; then
	force=true
	shift
fi

if (($# != 1)); then
	exit 1
fi

path=$1

if [[ -z ${path} || ${path} == */ ]]; then
	exit 1
fi

if [[ -L ${path} || -d ${path} ]]; then
	exit 1
fi

if [[ -e ${path} && ! -f ${path} ]]; then
	exit 1
fi

dir=$(dirname -- "${path}")

if [[ ! -d ${dir} ]]; then
	exit 1
fi

payload=$(head -c $((limit + 1)))

if [[ -z ${payload} ]] || ((${#payload} > limit)); then
	exit 1
fi

if [[ ${force} == false && -e ${path} ]]; then
	exit 2
fi

umask 077
tmp=$(mktemp -- "${dir}/.yassm-settings.XXXXXX")
trap 'rm -f -- "${tmp}"' EXIT

printf '%s' "${payload}" >"${tmp}"
chmod 600 -- "${tmp}"
mv -fT -- "${tmp}" "${path}"
trap - EXIT
