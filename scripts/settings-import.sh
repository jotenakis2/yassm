#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Reads the settings file the user chose and prints it on stdout.
#
#   settings-import.sh <path>
#
# Only a small regular file is accepted: a link, a special file or an oversized
# payload is refused before anything reaches QML. The read opens with
# O_NOFOLLOW and stops at 256 KiB.

limit=$((256 * 1024))
path=${1-}

if [[ -z ${path} || -L ${path} || ! -f ${path} ]]; then
	exit 1
fi

size=$(stat -c %s -- "${path}") || exit 1

if [[ ! ${size} =~ ^[0-9]+$ ]] || ((size > limit)); then
	exit 1
fi

timeout 5 dd if="${path}" iflag=nofollow bs=65536 count=4 status=none
