#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Reads the stored graph history for the shell.
#
#   load-history.sh <path>
#
# Only a small regular file is accepted: a link would let another process point
# the shared shell at an arbitrary target, a special file could block or stream
# forever, and an oversized history would be parsed whole at startup. The writer
# renames atomically, but the reader cannot rely on that when a path was planted
# before it.
#
# 256 KiB: the snapshot is ~32 KB, which leaves room for growth and still bounds
# what reaches the QML parser.

limit=$((256 * 1024))
path=${1-}

if [[ -z ${path} || -L ${path} || ! -f ${path} ]]; then
	exit 1
fi

size=$(stat -c %s -- "${path}") || exit 1

if [[ ! ${size} =~ ^[0-9]+$ ]] || ((size > limit)); then
	exit 1
fi

head -c "${limit}" -- "${path}"
