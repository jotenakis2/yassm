#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Reads the stored graph history for the shell.
#
#   load-history.sh <path>
#
# Only a small regular file is accepted: a link would let another process point
# the shared shell at an arbitrary target, and a special file could block or
# stream forever. The read itself opens with O_NOFOLLOW (dd), so a path swapped
# to a link between the check and the read still fails; it stops at 256 KiB, so
# an oversized history is truncated to invalid JSON and ignored, never parsed.
# This runs once at startup, and `dd` is the only process it spawns.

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
